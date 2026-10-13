---
description: Find dead code in a PHP or Go project, with the dead code a baseline hides. Sort each finding. In fix mode, delete the confirmed dead code on a branch
argument-hint: "[report|fix]  report (the default) only reads. fix deletes the confirmed dead code on a branch"
---

Invoke the `dead-code` skill via the Skill tool, passing `$ARGUMENTS` as its args.

Some clients don't load a skill that is a symlink, and the Skill tool then answers "Unknown skill".
If that happens, don't stop. Read `.claude/skills/dead-code/SKILL.md` and follow it yourself, with
`$ARGUMENTS` as its arguments. Its `allowed-tools` line is then advice, not a limit.

This project's client resolves typed `/name` commands only in `.claude/commands/`. It doesn't
look in `.claude/skills/`. That's the only reason this file exists. The skill itself is the
real source of behavior (same name, same frontmatter shape). Keep this file a thin pointer. Put
real changes in `.claude/agent-standards/skills/dead-code/SKILL.md` instead.
