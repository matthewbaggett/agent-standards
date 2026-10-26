---
description: Run a mass-development workteam across many repos from this meta session. Admit issues, start workers, merge verified green PRs under a grant, guard the build host, and report each tick
argument-hint: "[once] [max=N] [repos=a,b,c]  optional: once runs one tick with no loop. max is the most concurrent builds (default 3)"
---

Invoke the `workteam` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Unless `$ARGUMENTS` holds `once`, this command must end in a running `/loop`. A bare run of the
skill ends with the turn. Follow the skill's first section, `Gate`, and start the `loop` skill
with `5m /workteam` if no loop is running.

Some clients don't load a skill that's a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, don't stop. Read `.claude/skills/workteam/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/workteam/SKILL.md` instead.
