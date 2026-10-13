---
description: Refine and confirm a freetext issue report. File it in Forgejo. Wake or start this project's triage-loop worker
argument-hint: "<freetext>  the issue, in your own words, refined and confirmed before the command files it"
---

Invoke the `file-an-issue` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that is a symlink, and the Skill tool then answers "Unknown skill".
If that happens, don't stop. Read `.claude/skills/file-an-issue/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/file-an-issue/SKILL.md` instead.
