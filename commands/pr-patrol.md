---
description: Patrol the open PRs forever. Fix each red or conflicted PR in parallel, then patrol again, about once an hour when nothing is sick
argument-hint: "[max]  optional: the most workers at once (default 4)"
---

Invoke the `pr-patrol` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Unless `$ARGUMENTS` holds `once`, this command must end in a running `/loop`. A bare run of the
skill ends with the turn. Follow the skill's first section, `Gate`, and start the `loop` skill
if no loop is running.

Some clients don't load a skill that's a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, don't stop. Read `.claude/skills/pr-patrol/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/pr-patrol/SKILL.md` instead.
