---
description: Find everything that is blocked and waits on you. Print one table with context, show the pictures, ask the decisions, hand over the steps only you can do, check the result, and write it back
argument-hint: "[PR or issue index, or a topic]  optional, to narrow the search"
---

Invoke the `unblock` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients do not load a skill that is a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, do not stop. Read `.claude/skills/unblock/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It does not
look in `.claude/skills/`. That is the only reason this file exists. The skill itself is the
real source of behavior. Keep this file a thin pointer. Put real changes in
`.claude/agent-standards/skills/unblock/SKILL.md` instead.
