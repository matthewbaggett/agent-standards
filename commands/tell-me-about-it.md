---
description: Report a list of topics as one table with a status (ready, merged, busy, not started) and a short description, from live state
argument-hint: "[topics, comma separated]"
---

Invoke the `tell-me-about-it` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that's a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, don't stop. Read `.claude/skills/tell-me-about-it/SKILL.md` and follow it
yourself, with `$ARGUMENTS` as its arguments.

This project's client resolves typed `/name` commands only in `.claude/commands/`. That's the
reason this file exists.
