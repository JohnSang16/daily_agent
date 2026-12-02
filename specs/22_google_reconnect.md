# Spec 22: reconnect Google from the phone (approved by John 2026-12-02)

While the Google Cloud app is in Testing, Google expires the login every 7 days and calendar and gmail stop syncing. Today the only fix is `scripts/google_auth.py` on the host Mac. This adds a "reconnect google" button in settings.

## How it works
* The phone signs in with an iOS OAuth client (no secret, PKCE), in Apple's sign in sheet. It asks for the same two read only scopes as the script, nothing else.
* The phone sends only the one time code and its PKCE verifier to the agent. The agent trades them with Google through the guarded HTTP client and saves the token file. Tokens never go back to the phone and are never logged.
* After that, refreshes use the iOS client id saved in the token file, with no secret. A token file from the script still refreshes with the desktop secret.
* Setup, once: create an iOS OAuth client in Google Cloud for bundle id `com.johnsang.dailyagent`, then set `GOOGLE_IOS_CLIENT_ID` on the host and restart.

## Acceptance criteria
* AC22.1 `GET /google/connect` returns the iOS client id and the two allowlisted scopes, or `configured: false` when `GOOGLE_IOS_CLIENT_ID` is not set.
* AC22.2 `POST /google/connect` with a code, verifier and redirect uri trades the code with Google using the iOS client id and no secret, saves the refresh and access token plus the client id to the token file (mode 600), and returns `{"ok": true}` with no token in it.
* AC22.3 A redirect uri that is not the iOS client's own scheme is refused with 400 and nothing is sent to Google.
* AC22.4 When Google refuses the code, the agent returns 502 without token text and leaves the old token file alone.
* AC22.5 A refresh uses the token file's client id and no secret when the file has one, and the desktop secret otherwise.
* AC22.6 Settings shows "reconnect google" when the agent is configured for it. After a good reconnect it runs sync now.

## Not done
* The real fix for the weekly expiry is publishing the Google Cloud app (Audience, Publish app). Then the login stops expiring and this button is rarely needed.
