# Spec 25: rename any task from the phone (approved by John 2026-12-02)

Holding a task opens its edit sheet. Tasks the app made can change everything; synced tasks (iCollege, the vault, gmail) can change their title. Integrations stay read only: the new title lives only in the agent, never written back to the source.

## Acceptance criteria
* AC25.1 `PATCH /items/task-<id>` with only a title renames a synced task. Any other field on a synced task is refused with 400 and nothing changes.
* AC25.2 A renamed synced task keeps its new title through later syncs, and its other fields still follow the source.
* AC25.3 Events from synced calendars still can't be edited (404), as before.
* AC25.4 In the app, holding any task opens the edit sheet. A synced task shows only its title. Tapping the first card on Today opens the calendar on that task's day.
