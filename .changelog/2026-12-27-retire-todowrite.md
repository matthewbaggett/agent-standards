# These standards drop the `TodoWrite` task tool

**Action:** run `.claude/agent-standards/bin/install-tasklist-hook.sh`, then commit the result.
This change deletes `validate-tasklist.sh`. The installer removes its link and its settings
entry. A project that never ran the installer does nothing.

[Tool-Names.md](../docs/Topics/Tool-Names.md#task-list-and-wrap-up) now holds one table of the
task-list actions, with the tool for each app. Skills name the action. `/ward-status` reads the
beds file as the record.
