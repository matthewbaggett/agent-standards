---
description: Review the open PRs with the user. Owner-labelled tables, awaiting-review PRs apart from work to do, redundant PRs flagged, then pick which PRs of the user to work
argument-hint: "[own|all]  optional: own (default) shows only the PRs of the user. all adds other authors"
---

Invoke the `pr-backlog` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that's a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, don't stop. Read `.claude/skills/pr-backlog/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/pr-backlog/SKILL.md` instead.
