---
description: Review the open sessions, unblock the stopped ones, save their work, and archive what has finished
argument-hint: "[once] [report-only]"
---

Invoke the `dev-janitor` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients do not load a skill that is a symlink, and the Skill tool then answers `Unknown skill`.
When that happens, do not stop. Read `.claude/skills/dev-janitor/SKILL.md` and follow it
yourself, with `$ARGUMENTS` as its arguments.

This project's client resolves typed `/name` commands only in `.claude/commands/`. That is the
only reason this file exists. Keep it a thin pointer. Put real changes in
`.claude/agent-standards/skills/dev-janitor/SKILL.md` instead.
