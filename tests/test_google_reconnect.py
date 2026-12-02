"""Spec 22: reconnect Google from the phone."""

import json
import stat

from fastapi.testclient import TestClient

from app.config import Settings
from app.db import Base
from app.main import create_app
from app.scopes import ALLOWED_SCOPES
from app.sources.google_calendar import HttpCalendarClient

H = {"Authorization": "Bearer tok"}
CID = "123-abc.apps.googleusercontent.com"
REDIRECT = "com.googleusercontent.apps.123-abc:/oauth2redirect"


class Resp:
    def __init__(self, code, body):
        self.status_code, self.body = code, body

    def json(self):
        return self.body

    def raise_for_status(self):
        if self.status_code >= 400:
            raise RuntimeError(f"http {self.status_code}")


class FakeHttp:
    def __init__(self, resp):
        self.resp, self.calls = resp, []

    def request(self, integration, method, url, **kw):
        self.calls.append((integration, method, url, kw))
        return self.resp


def build(tmp_path, resp=None, **kw):
    s = Settings(
        _env_file=None,
        api_token="tok",
        database_url=f"sqlite:///{tmp_path}/t.db",
        google_token_path=str(tmp_path / "google_token.json"),
        **kw,
    )
    app = create_app(s, sources={})
    Base.metadata.create_all(app.state.session_factory.kw["bind"])
    app.state.http = FakeHttp(resp or Resp(200, {"refresh_token": "R1", "access_token": "A1"}))
    return app, TestClient(app)


def body(**kw):
    return {"code": "C", "code_verifier": "V", "redirect_uri": REDIRECT, **kw}


def test_AC22_1_connect_info(tmp_path):
    _, c = build(tmp_path, google_ios_client_id=CID)
    assert c.get("/google/connect", headers=H).json() == {
        "configured": True,
        "client_id": CID,
        "scopes": sorted(ALLOWED_SCOPES),
    }
    _, c = build(tmp_path)
    assert c.get("/google/connect", headers=H).json() == {"configured": False}


def test_AC22_2_trades_the_code_and_saves_the_token(tmp_path):
    app, c = build(tmp_path, google_ios_client_id=CID)
    r = c.post("/google/connect", headers=H, json=body())
    assert r.status_code == 200 and r.json() == {"ok": True}
    ((integration, method, url, kw),) = app.state.http.calls
    assert (integration, method, url) == (
        "google_oauth",
        "POST",
        "https://oauth2.googleapis.com/token",
    )
    assert kw["data"] == {
        "client_id": CID,
        "code": "C",
        "code_verifier": "V",
        "redirect_uri": REDIRECT,
        "grant_type": "authorization_code",
    }
    f = tmp_path / "google_token.json"
    assert json.loads(f.read_text()) == {
        "refresh_token": "R1",
        "access_token": "A1",
        "client_id": CID,
    }
    assert stat.S_IMODE(f.stat().st_mode) == 0o600


def test_AC22_3_wrong_redirect_is_refused(tmp_path):
    app, c = build(tmp_path, google_ios_client_id=CID)
    r = c.post("/google/connect", headers=H, json=body(redirect_uri="https://evil.example/cb"))
    assert r.status_code == 400 and app.state.http.calls == []
    _, c = build(tmp_path)  # not configured
    assert c.post("/google/connect", headers=H, json=body()).status_code == 400


def test_AC22_4_google_refusal_keeps_the_old_token(tmp_path):
    f = tmp_path / "google_token.json"
    f.write_text('{"refresh_token": "OLD"}')
    _, c = build(tmp_path, Resp(400, {"error": "invalid_grant"}), google_ios_client_id=CID)
    r = c.post("/google/connect", headers=H, json=body())
    assert r.status_code == 502 and "OLD" not in r.text and "R1" not in r.text
    assert json.loads(f.read_text()) == {"refresh_token": "OLD"}


def test_AC22_5_refresh_uses_the_token_client_when_present(tmp_path):
    secrets = tmp_path / "client_secret.json"
    secrets.write_text(json.dumps({"installed": {"client_id": "desk", "client_secret": "S"}}))
    tok = tmp_path / "t.json"
    tok.write_text(json.dumps({"refresh_token": "R", "client_id": CID}))
    http = FakeHttp(Resp(200, {"access_token": "NEW"}))
    HttpCalendarClient(http, str(secrets), str(tok))._refresh()
    assert http.calls[0][3]["data"] == {
        "client_id": CID,
        "refresh_token": "R",
        "grant_type": "refresh_token",
    }
    tok.write_text(json.dumps({"refresh_token": "R"}))
    http = FakeHttp(Resp(200, {"access_token": "NEW"}))
    HttpCalendarClient(http, str(secrets), str(tok))._refresh()
    assert http.calls[0][3]["data"]["client_secret"] == "S"
