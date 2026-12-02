import logging
import threading
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request

from app.agent.driver import KernelDriver
from app.agent.llm import AgentLlm
from app.agent.loop import Agent
from app.agent.solver import Solver
from app.api import (
    agent,
    ask,
    audit,
    banks,
    digest,
    eod,
    goals,
    google,
    health,
    local,
    money,
    sync,
    today,
)
from app.audit import DbAudit
from app.clock import SystemClock
from app.config import Settings
from app.db import make_session_factory, migrate
from app.http_client import GuardedHttpClient
from app.jobs.runner import Runner, banks_source, default_sources, scheduler_loop
from app.llm.anthropic_client import AnthropicClient
from app.llm.cli_client import ClaudeCliClient
from app.logging_config import new_request_id, setup_logging
from app.sources.plaid import PlaidClient

log = logging.getLogger("app")


def create_app(
    settings: Settings | None = None,
    llm=None,
    sources=None,
    plaid=None,
    agent_llm=None,
    agent_driver_factory=None,
) -> FastAPI:
    settings = settings or Settings()
    llm_given = llm is not None  # a test's fake llm answers ask too
    setup_logging(
        secrets=[
            settings.api_token,
            settings.anthropic_api_key,
            settings.plaid_secret,
            settings.token_encryption_key,
        ]
    )
    stop = threading.Event()

    @asynccontextmanager
    async def lifespan(app):
        if settings.auto_migrate:
            migrate(settings.database_url)
        if settings.sync_interval_minutes > 0:
            threading.Thread(
                target=scheduler_loop,
                args=(app.state.runner.run_all, settings.sync_interval_minutes * 60, stop),
                daemon=True,
            ).start()
        yield
        stop.set()

    app = FastAPI(lifespan=lifespan)
    app.state.settings = settings
    app.state.session_factory = make_session_factory(settings.database_url)
    http = GuardedHttpClient(DbAudit(app.state.session_factory, SystemClock()))
    app.state.http = http
    if llm is None and settings.llm_backend == "cli" and settings.llm_model:
        llm = ClaudeCliClient(settings.llm_model, settings.claude_cli_path)
    if llm is None and settings.anthropic_api_key and settings.llm_model:
        llm = AnthropicClient(http, settings.anthropic_api_key, settings.llm_model)
    app.state.llm = llm  # None: explanations use the template
    ask_llm = None
    if settings.ask_model and settings.ask_model != settings.llm_model:
        if settings.llm_backend == "cli":
            ask_llm = ClaudeCliClient(settings.ask_model, settings.claude_cli_path)
        elif settings.anthropic_api_key:
            ask_llm = AnthropicClient(http, settings.anthropic_api_key, settings.ask_model, 2000)
    app.state.ask_llm = llm if llm_given else (ask_llm or llm)
    if plaid is None and settings.plaid_client_id and settings.plaid_secret:
        plaid = PlaidClient(http, settings)
    app.state.plaid = plaid
    if sources is None:
        sources = default_sources(settings, http, plaid, llm)
    elif plaid is not None and "banks" not in sources:
        sources = {**sources, "banks": banks_source(settings, plaid)}
    app.state.runner = Runner(app.state.session_factory, sources, SystemClock())
    # spec 13: the homework agent exists only with both keys (or test fakes)
    if agent_llm is None and settings.anthropic_api_key and settings.kernel_api_key:
        agent_llm = AgentLlm(
            http, settings.anthropic_api_key, settings.agent_model, settings.agent_effort
        )
    if agent_driver_factory is None and settings.kernel_api_key:

        def agent_driver_factory():
            return KernelDriver(http, settings.kernel_api_key, settings.kernel_profile)

    app.state.agent = (
        Agent(
            app.state.session_factory,
            settings,
            agent_llm,
            SystemClock(),
            agent_driver_factory,
            solver=Solver(http, settings, app.state.session_factory, SystemClock())
            if settings.anthropic_api_key or settings.gemini_api_key
            else None,
        )
        if agent_llm is not None and agent_driver_factory is not None
        else None
    )
    app.state.agent_runner = lambda sid: threading.Thread(
        target=app.state.agent.run_until_idle, args=(sid,), daemon=True
    ).start()
    app.include_router(health.router)
    app.include_router(sync.router)
    app.include_router(google.router)
    app.include_router(local.router)
    app.include_router(goals.router)
    app.include_router(eod.router)
    app.include_router(agent.router)
    app.include_router(ask.router)
    app.include_router(digest.router)
    app.include_router(banks.router)
    app.include_router(money.router)
    app.include_router(audit.router)
    app.include_router(today.router)

    @app.middleware("http")
    async def request_id(request: Request, call_next):
        rid = new_request_id()
        response = await call_next(request)
        response.headers["X-Request-ID"] = rid
        log.info(
            "request_id=%s %s %s %s", rid, request.method, request.url.path, response.status_code
        )
        return response

    return app
