---
description: Refine and confirm a freetext issue report, file it in Forgejo, and wake or start this project's triage-loop worker
argument-hint: "<freetext>  the issue, in your own words — refined and confirmed before anything is filed"
---

Invoke the `file-an-issue` skill via the Skill tool, passing `$ARGUMENTS` as its args.

This command exists only because this project's client resolves typed `/name` invocations
against `.claude/commands/`, not `.claude/skills/` — the skill itself (same name, same
frontmatter shape) is the canonical source of behavior. Keep this file a thin pointer. Put any
real changes in `.claude/agent-standards/skills/file-an-issue/SKILL.md` instead.
