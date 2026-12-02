# Spec 24: migrate on start (approved by John 2026-12-02)

Today a deploy is pull, `alembic upgrade head`, restart. Forgetting the middle step leaves the database behind the code. The agent should bring its own database up to date when it starts, so a deploy is just pull and restart.

## Acceptance criteria
* AC24.1 `migrate(url)` upgrades the database at `url` to the newest migration, and running it again changes nothing.
* AC24.2 The app runs `migrate` on its database when it starts, before syncing. Turn it off with `AUTO_MIGRATE=false`.
* AC24.3 Running migrations does not reset the app's own logging.
