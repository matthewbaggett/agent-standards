---
description: Triage the tracker, then run the backlog as a ward — one worker per admissible issue group
argument-hint: "[n] [auto]  optional: cap the beds — `auto` admits to background workers instead of work chips"
---

Invoke the `triage-loop` skill via the Skill tool, passing `$ARGUMENTS` as its args.

This command exists only because this project's client resolves typed `/name` invocations
against `.claude/commands/`, not `.claude/skills/` — the skill itself (same name, same
frontmatter shape) is the canonical source of behavior. Keep this file a thin pointer. Put any
real changes in `.claude/agent-standards/skills/triage-loop/SKILL.md` instead.
