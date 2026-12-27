# A yes starts the worker, and waiting items stay on the task list

**No action.** A standing loop now starts a background worker when the user said yes and the app
lets the turn only propose a session. Sessions keep a `Waiting:` row for each open item, and the
metatron shows its queue on the task list. The reminder hook now counts
`mcp__ccd_turn__update_plan` as a change to the list.
