---
description: Harvest the open decisions from the tracker and the code. Ask them as multiple-choice questions. Write the answers back to the issues
argument-hint: "[issue numbers or a topic]  optional, to narrow the questions"
---

Invoke the `ask-me-questions` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that's a symlink, and the Skill tool then answers `Unknown skill`.
If that happens, don't stop. Read `.claude/skills/ask-me-questions/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/ask-me-questions/SKILL.md` instead.
