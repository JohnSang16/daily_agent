import logging

from sqlalchemy import create_engine, inspect, text

from app.db import migrate


def test_ac24_1_migrate_upgrades_to_head_and_is_idempotent(tmp_path):
    url = f"sqlite:///{tmp_path / 'm.db'}"
    migrate(url)
    migrate(url)
    eng = create_engine(url)
    cols = {c["name"] for c in inspect(eng).get_columns("transactions")}
    assert "logo_url" in cols
    with eng.connect() as c:
        assert c.execute(text("select count(*) from alembic_version")).scalar() == 1


def test_ac24_3_migrate_keeps_app_logging(tmp_path):
    log = logging.getLogger("app")
    log.disabled = False
    migrate(f"sqlite:///{tmp_path / 'l.db'}")
    assert not log.disabled


def _start(tmp_path, name, **kw):
    from fastapi.testclient import TestClient

    from app.config import Settings
    from app.main import create_app

    url = f"sqlite:///{tmp_path / name}"
    s = Settings(_env_file=None, api_token="t", database_url=url, **kw)
    with TestClient(create_app(s)):
        pass
    return inspect(create_engine(url)).get_table_names()


def test_ac24_2_app_migrates_on_start_unless_off(tmp_path):
    assert "alembic_version" in _start(tmp_path, "on.db")
    assert "alembic_version" not in _start(tmp_path, "off.db", auto_migrate=False)
