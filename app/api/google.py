"""Spec 22: reconnect Google from the phone. The phone signs in, the agent trades the code."""

import json
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel

from app.auth import require_token
from app.scopes import ALLOWED_SCOPES
from app.sources.google_calendar import TOKEN_URL

router = APIRouter(dependencies=[Depends(require_token)])


class Connect(BaseModel):
    code: str
    code_verifier: str
    redirect_uri: str


def _scheme(client_id: str) -> str:
    """123-abc.apps.googleusercontent.com -> com.googleusercontent.apps.123-abc"""
    return ".".join(reversed(client_id.split(".")))


@router.get("/google/connect")
def connect_info(request: Request):
    cid = request.app.state.settings.google_ios_client_id
    if not cid:
        return {"configured": False}
    return {"configured": True, "client_id": cid, "scopes": sorted(ALLOWED_SCOPES)}


@router.post("/google/connect")
def connect(body: Connect, request: Request):
    settings = request.app.state.settings
    cid = settings.google_ios_client_id
    if not cid or not body.redirect_uri.startswith(_scheme(cid) + ":/"):
        raise HTTPException(status_code=400, detail="not set up for this phone")
    data = {
        "client_id": cid,
        "code": body.code,
        "code_verifier": body.code_verifier,
        "redirect_uri": body.redirect_uri,
        "grant_type": "authorization_code",
    }
    try:
        r = request.app.state.http.request("google_oauth", "POST", TOKEN_URL, data=data)
        j = r.json() if r.status_code == 200 else {}
    except Exception:  # never echo the error: it can carry the code
        j = {}
    if not j.get("refresh_token"):
        raise HTTPException(status_code=502, detail="google refused the sign in, try again")
    f = Path(settings.google_token_path)
    tmp = f.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    tmp.touch(mode=0o600)  # private before the token is written
    token = {"refresh_token": j["refresh_token"], "access_token": j.get("access_token", "")}
    tmp.write_text(json.dumps(token | {"client_id": cid}))
    tmp.replace(f)
    return {"ok": True}
