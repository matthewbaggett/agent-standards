---
name: port-to-sw-agents
description: Diff this repo and its Shapeways sibling, github.com/manuevo-tech/sw-agents, find the gaps on each side, rewrite each one in the target's own tooling and voice, and open a pull request on the target repo. Runs mostly agent-standards to sw-agents. It ports the other way only when sw-agents creates something truly repo-agnostic.
argument-hint: "(no arguments: always does a full pass over both repos)"
allowed-tools: Bash(git *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(gh *), Bash(diff *), Bash(find *), Read, Grep, Glob, Edit, Write, AskUserQuestion
---

# Port to/from sw-agents

`agent-standards` (this repo, Forgejo, through the `tools/forgejo/` scripts) and
[sw-agents](https://github.com/manuevo-tech/sw-agents) (GitHub/`gh`, Linear)
aren't submodule-linked. sw-agents started as a hand-port of this repo's rules for Shapeways.
It then diverged. It uses a different tracker and a different Version Control System (VCS)
host. It has its own tightened writing-style rules, its own `hooks/workspace` fleet system,
and its own `weekly-qc` and `self-check` skills. Nothing here updates the other on its own.

This skill is the repeatable version of the sync pass that already happened by hand at least
twice (sw-agents PRs #3 and #6). Read the newest entries in sw-agents' own
`docs/Plans/repo-plan.md` before starting. It's the decision log of every prior pass. It
states what was already considered and rejected.

## This skill never leaves this repo

**Don't port `skills/port-to-sw-agents/` itself to sw-agents.** A skill whose whole job is
comparing agent-standards and sw-agents makes no sense sitting inside sw-agents. It would be
comparing its own repo with itself. When you list agent-standards' skills for forward-port
candidates, skip this one before it ever reaches the candidate list.

**Don't name or describe this skill anywhere the sw-agents side of the work will see.** Don't
name it in the branch name, the commit messages, the PR title or body, or
`docs/Plans/repo-plan.md`. Write every sw-agents-facing artifact exactly as a person working
that repo by hand would write it. sw-agents' own history has no mention of how agent-standards
changes reach it. This pass should read the same way. If the reverse direction ever needs a
similar note in agent-standards' own commit or PR, the same rule applies in reverse. Describe
the change, not the mechanism that found it.

## Step 1: Read both repos' current state

- Run `git -C <agent-standards> log --oneline -20`, and the same for sw-agents, to see what's
  landed since the last pass.
- Read sw-agents' `docs/Plans/repo-plan.md` in full. Its "Decisions made" entries record what
  was already ported. Just as important, they record what was **clearly declined and why**
  (at last check: no `issue-triage`/`triage-loop` skill, no `Claude-in-CI.md` topic, no
  claim-label/time-ledger system). Don't propose one of these again without new information
  the prior pass didn't have. That's just re-litigating a settled call.
- List the files unique to each side (`diff <(cd agent-standards && find . -type f ...) <(cd
  sw-agents && find . -type f ...)`). Diff every file both sides carry under the same path
  too. This catches content that drifted even where the filename didn't change.

## Step 2: Build the candidate list

A candidate earns a spot on the list only if it clears these:

- **Genuinely new or improved**: not already covered by content that just uses different
  words for the same rule. Check before you assume a gap (for example, ASD-STE100 core rules
  already exist near-identically on both sides, under different section headers).
- **Not already declined** by name in the target repo's own decision log (see Step 1).
- **Generic enough to survive the rewrite** in Step 3. A rule or skill often isn't a good
  candidate when it's tied to one repo's setup. Examples: specific tracker fields,
  ward/bed terms, or a fleet system the other side doesn't run. That's true even when
  it's well-written. `babysit-ci` (the CI
  watch-to-green loop) ports cleanly, because it already says it works on its own.
  `ward-status`, `ward-cleanup`, `issue-triage`, and `triage-loop` don't port
  cleanly. Their whole design is the tracker-triage ward round the other repo doesn't have.
- **Not a decision only a human can make for the target repo.** For example, sw-agents' own
  repo-plan leaves starting a `languages/`/`frameworks/` layer for "once the same fact shows
  up in two or more Shapeways repos." That call needs knowledge of those repos' actual stacks
  this skill doesn't have. Leave calls like that alone. Note them for the user instead of
  forcing them.

Sort into two lists: forward (agent-standards to sw-agents) and reverse (sw-agents to
agent-standards). Forward is the default direction, and it should usually be the larger list.
Reverse only holds something sw-agents created that stands on its own outside Shapeways'
specific setup.

## Step 3: Adapt, don't copy

Every ported item gets rewritten, never copy-pasted, because the two repos differ in more than
file layout:

| Axis | agent-standards | sw-agents |
|---|---|---|
| CLI for tracker and VCS | The `tools/forgejo/forgejo-*.sh` scripts (Forgejo) | `gh` (GitHub) |
| Issue tracker | Forgejo issues, milestones, labels | Linear |
| Claiming work in flight | A claim label or comment convention | The tracker's own assignee field |
| CI | Forgejo Actions, `act` locally | GitHub Actions |
| Writing voice | ASD-STE100, with room for a longer clause structure | ASD-STE100, plus sw-agents' own added strictness: no dash or semicolon joining clauses, and `can not`/`do not` always spelled out in full |
| Submodule mount point | `.claude/agent-standards` | `.claude/sw-agents` |

Swap every `forgejo-*.sh` script call for the `gh` equivalent, or the other way round. Don't just note
"adjust for your tracker": a skill that doesn't run out of the box isn't ported. It's homework
left for someone else. Rewrite prose in the target's own voice, matching its existing files'
sentence rhythm, not a literal translation. Drop any feature the swap can't keep. For
example, this Forgejo instance has no job-rerun API and needs a browser-based rerun step,
while `gh run rerun --job` exists natively. So the sw-agents version of `babysit-ci` gets to
be simpler than the original, not a same-shaped workaround.

A skill's own text might state what it doesn't do, or hand off to another skill. If that other
skill doesn't exist on the target side, either fold the necessary fragment in, or drop the
cross-reference. A dangling "call `/x` for that part," where `/x` was never ported, is worse
than not mentioning it.

## Step 4: Land each direction as its own pull request

- **Forward, on sw-agents:** use `gh`. sw-agents' own `CLAUDE.md` names it as the repo's tool.
  This repo's own script-first rule governs Forgejo repos, not every repo an agent-standards
  session happens to touch. See this repo's own `CLAUDE.md`: "Check the consuming repo's
  `CLAUDE.md` for which one applies." Branch, commit, push, and open the pull request the way
  sw-agents' own `docs/Topics/VCS.md` describes. Update sw-agents' `docs/Plans/repo-plan.md`
  with a "Decisions made this pass" entry, in the same style as its existing entries. State
  what landed and why, the same way a person doing this by hand would, with no mention of this
  skill (see [This skill never leaves this repo](#this-skill-never-leaves-this-repo)).
- **Reverse, on agent-standards:** open the pull request with `forgejo-pr.sh create '<title>'
  --base main --body-file <file>`, per this repo's own `docs/Topics/VCS.md`. Never use `gh`
  here. See [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-prsh).
- **Respect each repo's working-agreement mode.** Neither repo currently declares PR mode in
  its `CLAUDE.md`, so both default to ask-permission mode. Commit and push only once the user
  has asked for it. A direct user instruction to run this skill and open the pull request is
  that ask, for the scope of this pass. Don't re-ask per commit. But don't take it as blanket
  permission for anything the user didn't actually request either. For example, don't merge
  either pull request without asking.
- **Never force-push, on either side.**

## Step 5: Report

Give one list per direction: what landed, in one line each, plus the two pull request links.
Also list anything that looked like a candidate but got dropped in Step 2 or Step 3. Give the
one-clause reason why, so the next pass doesn't have to re-discover it.
