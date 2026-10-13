---
description: Triage the tracker. Then run the backlog as a ward, one worker per admissible issue group
argument-hint: "[n] [interactive]  optional: cap the beds, `interactive` admits to work chips instead of background workers"
---

Invoke the `triage-loop` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that is a symlink, and the Skill tool then answers "Unknown skill".
If that happens, don't stop. Read `.claude/skills/triage-loop/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/triage-loop/SKILL.md` instead.
