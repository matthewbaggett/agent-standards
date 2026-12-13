---
description: Find everything that waits on the user, feedback and remote hands. Print one table, ask the decisions, hand over the steps only the user can do, check the result, and write it back
argument-hint: "[PR or issue index, or a topic]  optional, to narrow the search"
---

Invoke the `need-your-input` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients do not load a skill that is a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, do not stop. Read `.claude/skills/need-your-input/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It does not
look in `.claude/skills/`. That is the only reason this file exists. The skill itself is the
real source of behavior. Keep this file a thin pointer. Put real changes in
`.claude/agent-standards/skills/need-your-input/SKILL.md` instead.
