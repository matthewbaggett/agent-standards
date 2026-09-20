---
name: port-to-sw-agents
description: Diff this repo against its Shapeways sibling, github.com/manuevo-tech/sw-agents, find capabilities on each side the other is missing, rewrite each one in the target's own tooling and voice, and open a pull request on the target repo. Runs mostly agent-standards to sw-agents. It ports the other way only when sw-agents originates something genuinely repo-agnostic.
argument-hint: "(no arguments — always does a full pass over both repos)"
allowed-tools: Bash(git *), Bash(tea *), Bash(gh *), Bash(diff *), Bash(find *), Read, Grep, Glob, Edit, Write, AskUserQuestion
---

# Port to/from sw-agents

`agent-standards` (this repo, Forgejo/`tea`) and
[sw-agents](https://github.com/manuevo-tech/sw-agents) (GitHub/`gh`, Linear) are **not**
submodule-linked. sw-agents started as a hand-port of this repo's rules for Shapeways, then
diverged: different tracker, different VCS host, its own tightened writing-style rules, its
own `hooks/workspace` fleet system, its own `weekly-qc` and `self-check` skills. Nothing here
updates the other automatically. This skill is the repeatable version of the sync pass that
already happened by hand at least twice (sw-agents PRs #3 and #6) — read the newest entries in
sw-agents' own `docs/Plans/repo-plan.md` before starting, it is the decision log of every prior
pass and states what was already considered and rejected.

## This skill never leaves this repo

**Do not port `skills/port-to-sw-agents/` itself to sw-agents.** A skill whose whole job is
"diff agent-standards against sw-agents" makes no sense sitting inside sw-agents — it would be
diffing its own repo against itself. When enumerating agent-standards' skills for forward-port
candidates, skip this one before it ever reaches the candidate list.

**Do not name or describe this skill anywhere the sw-agents side of the work will see.** Not
in the branch name, not in commit messages, not in the PR title or body, not in
`docs/Plans/repo-plan.md`. Write every sw-agents-facing artifact exactly as a person working
that repo by hand would write it — sw-agents' own history has no mention of how agent-standards
changes reach it, and this pass should read the same way. If the reverse direction ever needs a
similar note in agent-standards' own commit/PR, the same rule applies in reverse: describe the
change, not the mechanism that found it.

## Step 1: read both repos' current state

- `git -C <agent-standards> log --oneline -20` and the same for sw-agents, to see what's
  landed since the last pass.
- Read sw-agents' `docs/Plans/repo-plan.md` in full — its "Decisions made" entries record
  what was already ported, and, just as importantly, what was **explicitly declined and why**
  (at last check: no `issue-triage`/`triage-loop` skill, no `Claude-in-CI.md` topic, no
  claim-label/time-ledger apparatus). Proposing one of these again without new information the
  prior pass didn't have is just re-litigating a settled call — don't.
- List files unique to each side (`diff <(cd agent-standards && find . -type f ...) <(cd
  sw-agents && find . -type f ...)`), and diff every file both sides carry under the same
  path, to catch content that drifted even where the filename didn't change.

## Step 2: build the candidate list

A candidate earns a spot on the list only if it clears all of these:

- **Genuinely new or improved**, not already covered by content that just uses different
  words for the same rule (check before assuming a gap — e.g. ASD-STE100 core rules already
  exist near-identically on both sides under different section headers).
- **Not already declined** by name in the target repo's own decision log (see Step 1).
- **Generic enough to survive the adaptation** in Step 3 — a rule or skill that's inseparable
  from one repo's specific tracker fields, ward/bed vocabulary, or a fleet system the other
  side doesn't run, is not a good candidate even if it's well-written. `babysit-ci` (CI
  watch-to-green loop) ports cleanly because it already documents itself as invokable
  standalone. `ward-status`/`ward-cleanup`/`issue-triage`/`triage-loop` don't, because their
  whole design is the tracker-triage ward round the other repo doesn't have.
- **Not a decision only a human can make for the target repo** — e.g. whether to start a
  `languages/`/`frameworks/` layer is explicitly left by sw-agents' own repo-plan as "once the
  same fact shows up in two or more Shapeways repos," which needs knowledge of those repos'
  actual stacks this skill doesn't have. Leave calls like that alone. Note them for the user
  instead of forcing them.

Sort into two lists: forward (agent-standards → sw-agents) and reverse (sw-agents →
agent-standards). Forward is the default direction and should usually be the larger list.
Reverse only holds something sw-agents originated that stands on its own outside Shapeways'
specific setup.

## Step 3: adapt, don't copy

Every ported item gets rewritten, never copy-pasted, because the two repos differ in more than
file layout:

| Axis | agent-standards | sw-agents |
|---|---|---|
| Tracker/VCS CLI | `tea` (Forgejo) | `gh` (GitHub) |
| Issue tracker | Forgejo issues, milestones, labels | Linear |
| Claiming work in flight | A claim label / comment convention | The tracker's own assignee field |
| CI | Forgejo Actions, `act` locally | GitHub Actions |
| Writing voice | ASD-STE100, allows a longer clause structure | ASD-STE100, plus sw-agents' own added strictness: no dash or semicolon joining clauses, "can not"/"do not" always spelled out |
| Submodule mount point | `.claude/agent-standards` | `.claude/sw-agents` |

Concretely: swap every `tea` invocation for the `gh` equivalent (or vice versa) rather than
noting "adjust for your tracker" — a skill that doesn't run out of the box isn't ported, it's
homework left for someone else. Rewrite prose in the target's own voice, matching its existing
files' sentence rhythm, not a literal translation. Drop any capability the swap can't preserve
(for example, this Forgejo instance has no job-rerun API and needs a browser click, while
`gh run rerun --job` exists natively, so the sw-agents version of `babysit-ci` gets to be
simpler than the original, not a same-shaped workaround).

If a skill's own text also states what it doesn't do or hands off to another skill, and that
other skill doesn't exist on the target side, either fold the necessary fragment in or drop
the cross-reference — a dangling "call `/x` for that part" where `/x` was never ported is
worse than not mentioning it.

## Step 4: land each direction as its own PR

- **Forward, on sw-agents:** use `gh` — sw-agents' own `CLAUDE.md` names it as the repo's tool,
  and this repo's own tea-only rule governs Forgejo repos, not every repo an agent-standards
  session happens to touch (see this repo's own `CLAUDE.md`: "Check the consuming repo's
  `CLAUDE.md` for which one applies"). Branch, commit, push, open the PR the way sw-agents'
  own `docs/Topics/VCS.md` describes. Update sw-agents' `docs/Plans/repo-plan.md` with a
  "Decisions made this pass" entry in the same style as its existing entries — state what
  landed and why, the same way a person doing this by hand would, with no mention of this
  skill (see the exclusion rule above).
- **Reverse, on agent-standards:** use `tea`, per this repo's own `docs/Topics/VCS.md`.
- **Respect each repo's working-agreement mode.** Neither repo currently declares PR mode in
  its `CLAUDE.md`, so both default to ask-permission: commit and push only once the user has
  asked for it. A direct user instruction to run this skill and open the PR **is** that ask for
  the scope of this pass — don't re-ask per commit, but don't take it as blanket permission for
  anything the user didn't actually request either (e.g. don't merge either PR without asking).
- **Never force-push, on either side.**

## Step 5: report

One list per direction: what landed, in one line each, plus the two PR links. Anything that
looked like a candidate but got dropped in Step 2 or Step 3, with the one-clause reason why —
so the next pass doesn't have to re-discover it.
