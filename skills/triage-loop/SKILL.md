---
name: triage-loop
description: Triage the tracker the way /issue-triage does, then fan out instead of starting one group — measure how many worktree stacks this machine can actually carry, pick that many groups that don't touch each other's files, and offer one work chip each; re-run to top the fleet back up as work lands
argument-hint: "[n]  optional: cap the number of chips, overriding the measured capacity"
allowed-tools: Bash(tea *), Bash(git *), Bash(rg *), Bash(date *), Read, Grep, Glob, Write, Skill, AskUserQuestion, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task, mcp__ccd_session_mgmt__get_session, mcp__ccd_session_mgmt__set_session_title, mcp__ccd_session_mgmt__send_message
---

`/issue-triage` reads the tracker, orders it, starts the top group and hands everything else
forward as **one** chip. That is correct for one pair of hands and wrong for a machine that can
run several worktrees at once: the backlog drains at one group per pass no matter how much
capacity is sitting idle.

**This skill does the same index and then fans out.** Same gather, same verification, same waves
and groups — then it measures how many worktree stacks this machine can actually carry, picks
that many groups **that do not touch each other's files**, and offers one chip each. Run it
again as those land and it tops the fleet back up.

**It starts no work itself.** That is the whole difference, and it is what makes the skill safe
to re-run:

| This skill does | It never does |
|---|---|
| Read the tracker, verify, order, group, label, milestone, comment, file | `git commit`, `git push`, `git switch -c`, or open a PR |
| Measure the fleet and the machine | Create or remove a worktree — a chip's session does that when the user clicks it |
| Spawn chips, dismiss superseded ones | Claim an index — see *Chips don't claim*, Phase 4 |

**No commit permission is taken or needed.** `Write` is for scratchpad files staged for `tea`,
not for repo source. A decision that implies a code change becomes an issue, not a diff.

**Neither claim nor ledger row.** A fan-out is a sweep across many indexes and works none of them —
VCS.md, *What gets timed*. Forty issues must not produce forty ledger entries, and a claim
staked by a session that is not doing the work is the dead claim the convention exists to
prevent. **The sessions the chips start claim and time their own indexes**; this one tells them
to, in the chip prompt.

**Forgejo (`git.grey.ooo`) is canonical. Use `tea`, never `gh`** — see
`.claude/agent-standards/docs/Topics/VCS.md`.

**Argument `$1` (optional):** a hard cap on the number of chips. It only ever lowers the
measured figure — `/triage-loop 2` on a machine measuring 4 offers 2; on a machine measuring 1
it still offers 1. Empty means take the measurement.

---

## Phase 1 — Index the tracker

**Note this session's own id first** (`mcp__ccd_session_mgmt__get_session`, `session_id: "self"`)
— every chip's prompt in Phase 4 carries it as the callback address, and there is no later point
where it is cheaper to fetch.

**Run `/issue-triage`'s Phases 1–5 unchanged, and do not restate them here.** Gather (issues,
comments, open PRs with mergeability), verify each claim against the code, order into waves,
group what should be worked together, apply milestones and labels, write back what you learned.
Every rule there applies as written: trust a current verification instead of re-running it,
stamp new comments with their commit, `-L` adds and never replaces, ask the dialog rather than
guessing.

Three outputs of that pass are this skill's inputs, and it cannot run without them:

| From `/issue-triage` | Used here for |
|---|---|
| The **groups** and their leads (Phase 3) | The unit a chip hands out. A chip is never half a group. |
| The **files each group touches** (Phase 2 notes) | Phase 3's disjointness test — the constraint that usually binds |
| The **conflicting paths** of every unmergeable PR (Phase 1) | Territory no chip may be given |

**Print the board** (`/issue-triage`, *The board*) at the end of this phase and at the end of the
pass. It is the same board — build, work, progress — and the Work table matters more here than
anywhere else, because a fan-out's whole risk is two sessions on one index.

**Before reporting a dead end, clear the questions that are causing it.** `/issue-triage` Phase 5
already asked the four `needs-scoping` questions that most change the approach and left the rest
under `## What is *not* established` — a fan-out has more reason to clear that backlog than a
single-lane pass does, because every answer can unblock a whole extra chip rather than just move
the one group already being started. If `needs-scoping` or an open question is the reason fewer
groups are available than the machine could carry, run `/ask-me-questions needs-scoping`
(`.claude/skills/ask-me-questions/SKILL.md`) before giving up on this pass. If invoking it mid-phase
isn't practical, approximate it inline — the same popup questions through `AskUserQuestion`,
written back into the issue the way that skill does, `needs-scoping` removed once answered — then
re-run this phase's grouping over what just got answered.

**Stop here and say so if nothing is groupable even after that.** A tracker whose every open
issue is `blocked`, or still `needs-scoping` with nobody able to answer right now, has no fan-out
in it, and offering chips over it would spend real worktrees on re-reading. That is a result;
report it.

## Phase 2 — Measure what the machine can carry

**Capacity is measured, never assumed**, and it is the smallest of three ceilings. Two of them
are about the machine and one is about the work; in practice the work binds first.

### The three ceilings

```text
chips = min( machine − fleet_already_up ,  disjoint_groups ,  $1 if given )
```

**1 — Machine.** Each worktree is its own stack (compose project, container group, or whatever
this project's local-dev tooling spins up), and the trap is dividing the wrong resource figure:

```bash
# Adapt these to whatever runs your project's dev stack — the shape below assumes
# Docker Compose, since that is the common case, but the measurement matters more
# than the tool:
sysctl -n hw.memsize                                    # the host's total — NOT necessarily the binding figure
docker info --format '{{.NCPU}} cpus, {{.MemTotal}} bytes'   # what the container runtime is actually allotted
docker ps --format '{{.Label "com.docker.compose.project"}}' | sort | uniq -c
docker stats --no-stream --format '{{.Name}} {{.MemUsage}}'
```

> **Divide the resource the container runtime is actually allotted, not the host's raw figure.**
> On macOS in particular, Docker Desktop runs everything inside a VM with its own memory cap,
> and every dev stack lives inside that smaller number — budgeting from the host's total
> overcommits, and the failure arrives as an OOM-killed database mid-test-run, not as a refusal
> to start.

**Measure and record your own baseline before trusting any number in this file** — the figures
below are illustrative of one past calibration, not a value to reuse on a different machine or
a different project's stack:

| Fact | What to record |
|---|---|
| Containers per worktree stack | Count them (`docker ps` grouped by project label), plus any shared/machine-wide container counted once |
| Idle footprint of a stack | `docker stats` right after a stack comes up, before running anything |
| Working footprint (tests running, DB warm) | `docker stats` mid-test-run — **this is the divisor**, not the idle figure, since idle underestimates by several times |
| Container-runtime memory ceiling | Whatever `docker info` (or equivalent) reports as allotted, not the host's |
| Dev port pool | However this project's tooling assigns ports per worktree — check it's wide enough that it's never the binding constraint |

**2 — Fleet already up.** Capacity already spent, and some of it is spent on nothing. Use
whatever this project's worktree/stack tooling exposes to list what's running and what's
reapable — a `Makefile` target, a script, or plain `git worktree list` plus `docker ps` if
there's nothing more specific. Read the reapable list **before** subtracting: a landed stack
idle for a while is free capacity nobody has collected. Never reap without saying so first —
if the sweep destroys volumes or other state, that is exactly the kind of action to flag before
taking. `stopped` stacks hold disk and a port but no memory; count them against the port pool,
not the RAM budget.

One failure mode is worth checking for because it is terminal rather than slow, if this
project's stacks are Docker-Compose-based: **compose can leak per-stack networks on a bad
teardown**, each holding a subnet out of Docker's address pool, and a machine that runs out
cannot start any new stack at all. If `docker network ls` shows zero-container networks left
over from removed stacks, say so — that is a lower ceiling than RAM and it does not announce
itself.

**3 — Disjoint groups.** Phase 3 below. This is normally the smallest of the three, and it is the
one more hardware cannot raise.

### Say the arithmetic out loud

Report the measurement as a table, not a number — a bare "capacity: 3" is unfalsifiable, and the
user is the one who knows whether they are about to run a build on this laptop:

```markdown
| Ceiling | Value | From |
|---|---|---|
| Machine | 4 | container-runtime memory ÷ measured working footprint per stack |
| Fleet already up | −2 | 2 stacks running (1 reapable — say the word) |
| Disjoint groups | 3 | 5 groups, 2 overlap territory already taken |
| **Chips** | **2** | the smallest of the three |
```

**When the ceilings disagree by a lot, ask.** Machine 4 / disjoint 1 means the backlog cannot use
this machine and the honest move may be to widen the grouping; machine 1 / disjoint 6 means the
work is there and the machine is the problem, and reaping or closing something is the fix. Both
are the user's call, so put them in `AskUserQuestion` with a recommendation rather than silently
offering one chip.

## Phase 3 — Pick groups that cannot collide

**Two chips whose groups touch the same file are one merge conflict with extra steps.** They will
be worked in parallel, land days apart, and the second one arrives at exactly the `mergeable ✖`
that `/issue-triage` Phase 6 exists to unstick. Selecting disjoint territory is the only thing
this skill does that `/issue-triage` does not, and it is the part worth getting right.

Greedy, in wave order:

1. Start from the ordered groups. Take the highest.
2. **Union its file set into `taken`** — the files Phase 2's verification recorded, widened to
   the directory where a change is obviously going to spread (a service's whole directory, not
   the one file the issue names).
3. For each next group in order: if its file set intersects `taken`, **skip it** and move on. It
   is not dropped from the backlog, it is deferred to the pass after the current one lands.
4. Stop at the Phase 2 figure.

Seeded into `taken` before you start, because they are already spoken for:

| Territory | Why |
|---|---|
| Every unmergeable PR's conflicting paths | A chip editing them makes an existing conflict worse |
| Every group held by another session's `⏳in-progress` | Someone is in there now |
| Files the whole repo touches — a lockfile, the main compose/config file, `.github/workflows/**` | Two branches editing a shared file always conflict. **At most one chip may own these**, and it should be the one whose work genuinely needs them. |

Three rules the greedy walk does not encode:

- **A prerequisite and its dependant never split across chips.** If B needs A, either they are
  one group (`/issue-triage` Phase 3's second test) or B waits for the next pass. Two chips where
  one cannot be verified until the other lands is a chip that will be handed back.
- **Fewer, cleaner chips beat filling the fleet.** An unused worktree slot costs nothing; a chip
  whose territory was a stretch costs a conflict, a wasted session and a hand-back. If only two
  groups are genuinely disjoint on a machine measuring four, offer two and say why.
- **Name each chip's branch now**, in `<type>/<short-description>` form off the group's outcome
  (`fix/mailer-transport-missing`, never `fix/issues-12-14-19`). Two sessions picking their own
  names independently is how you get near-duplicates, and the loop needs a name to recognise its
  own work by on the next iteration.
- **Name each chip's session title too**, per VCS.md's *Session titles mirror the branch* —
  `#<lead-index> <branch>` until a PR exists, `PR#<index> <branch>` after. A dozen worktree chips
  in one sidebar are indistinguishable without this, and it is cheap only if the chip titles
  itself on start rather than the user renaming a dozen sessions by hand afterward.

## Phase 4 — Offer the chips

One `spawn_task` per selected group. They appear for the user and do nothing until clicked, so
they start no work on their own and need no permission.

> **Chips don't claim — the sessions they start do.** `⏳in-progress` applied here would mark
> every offered group as live work the moment the chips appear, including the ones nobody ever
> clicks, and the next session would skip real work on the strength of a claim behind which
> nothing is happening. A chip that is never clicked must leave the tracker exactly as it found
> it. **Every chip prompt therefore instructs its session to claim on start** and to release on
> every exit path (VCS.md, *Claiming work in flight*) — label *and* claim line, so the claim
> names the session that is actually doing the work rather than this one. That is the sentence
> that makes the fan-out safe, so it is not optional and not paraphrasable away.

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars, the *outcome* — `Fix the unset mailer transport (3 issues)` |
| `tldr` | One or two plain sentences on what the session will do. No paths, no indexes. |
| `prompt` | Self-contained — it runs with none of this conversation. See below. |

Each prompt carries, and a chip missing any of these will re-derive it at the user's expense:

- **The repo and the group** — every index as a full URL (nothing resolves `#12` outside a
  Forgejo text field), which is the lead, and one line on why they are one job.
- **What this pass already established**: the verification, the commit it was made against, and
  the paths it cites — so the session trusts it instead of re-running it.
- **The branch name** Phase 3 assigned, and to cut it off `main`.
- **The territory it owns, and the territory it must not touch** — name the other chips' file
  sets explicitly. This is the only defence against two clicked chips colliding, and neither
  session can see the other's prompt.
- **Claim on start, release on every exit path.** Verbatim, per the callout above.
- **Title itself on start, and again once the PR opens.**
  `mcp__ccd_session_mgmt__set_session_title` with `session_id: "self"` — `#<idx> <branch>` first,
  `PR#<idx> <branch>` once `tea pulls create` returns an index. This is the naming Phase 3
  assigned, applied to the session the same way the branch name is applied to the checkout.
- **The callback session id** (captured in Phase 1) **and when to message it.** On finishing —
  draft PR opened, blocked, or handed back — `mcp__ccd_session_mgmt__send_message` that id with
  the outcome and the index(es) it closes, so the session that spawned this chip can re-measure
  and top up without waiting out a full `/loop` interval. Unavailable in unattended sessions
  (scheduled-task runs, remote-dispatched) — those fall back to the timer, which is why Phase 5
  still recounts from the tracker rather than trusting messages alone.
- **Finish as a draft PR**, `Closes #<idx>` per line, and time logged to each member
  (`/issue-triage` Phase 6, step 6 has the apportionment rule).
- **That sibling chips are running in parallel**, so a conflict with `main` is expected and
  `/resolve-pr-conflicts` is the answer to it, not a rebase.

Superseding a chip from an earlier iteration means `spawn_task` first, then `dismiss_task` the
old id — never the reverse, or a click lands on nothing in between. Dismiss a chip whose group
this pass has just watched land, or whose territory has been taken by something else.

## Phase 5 — Loop

The name is the point: one fan-out fills the fleet, and the fleet drains as PRs land. Each
iteration is Phases 1–4 again against a tracker that has moved.

**Re-running is cheap by construction** — the pass takes no claim, opens no ledger row, starts no
work, and `/issue-triage`'s Phase 2 rule means every verification stamped by the last iteration
is trusted rather than repeated. A loop that re-verifies the whole tracker every twenty minutes
is a misconfigured loop, not a thorough one.

**A chip's completion message is a trigger, not just an FYI — and so is the harness's own
"background task has ended" notification.** Two different signals arrive as a chip finishes,
and both mean the same thing: *keep the work train going*.

| Signal | What it means | What to do |
|---|---|---|
| The chip's own `send_message` callback (Phase 4) | The session said what happened — landed, blocked, or handed back | Read the outcome, then run the steps below |
| The harness's "background task has ended" notification | The worktree session closed, whether or not it managed to message first | Treat exactly like a completion message — it is one, even with no text attached |

**Do not just acknowledge either signal and stop — run the steps below before ending your turn**,
in the same response that received the signal. A one-line "noted, will recount on the next tick"
is the failure mode this rule exists to close off: the whole point of messaging back is to
*avoid* waiting on the `/loop` interval, and a session sitting idle for the rest of the interval
with capacity free and backlog waiting is exactly the outcome the fan-out is supposed to prevent.
The `/loop` interval is still the fallback — for chips that couldn't message (crashed, unattended)
and as a backstop against a message that never arrives — which is why the recount below still
reads the tracker rather than trusting messages alone, but it is a fallback, not the primary
mechanism: a live signal always pre-empts waiting for it.

**A landed chip is capacity freed, not work still owed** — don't recreate a chip for an index a
completion signal just closed. What the recount is actually checking is whether *something else*
in the backlog can now use the freed slot: a group deferred earlier for lack of capacity, a group
that was blocked on the just-landed work, or the same territory reopened if the chip was handed
back rather than landed.

Per iteration:

1. **Board first** — build, work, progress, `Δ` against the previous iteration.
2. **Recount.** What landed? What is still open? Which chips were clicked, and which are still
   sitting there unclicked? Cross-check against any completion messages received since the last
   pass, but don't stop at them — a chip that never got to message (crashed, unattended, declined
   to) still shows up here as a tracker change.
3. **Reclaim.** Check whatever this project uses to list reapable stacks; if landed stacks are
   idle, say so and offer to reap them.
4. **Re-measure** (Phase 2). Capacity moves as stacks come up and go away.
5. **Top up** to the new figure — count *unclicked chips still outstanding* against it, or each
   iteration offers the same work again under a new id.
6. **Stop when there is nothing to hand out**, and say which: no disjoint group left, no machine
   capacity left, or nothing open that isn't `blocked`/`needs-scoping`/claimed. Those are three
   different problems with three different fixes, and "no chips this time" tells the user none
   of them.

Pair with `/loop` for the timer rather than building one here — `/loop 30m /triage-loop`. Pick
the interval off how fast this repo's CI actually turns a PR around; an iteration that fires
before anything could have landed produces an identical board and no chips.

## Cookbook

| Task | Command |
|---|---|
| Everything about indexing the tracker | `/issue-triage` Phases 1–5 — not restated here |
| The board (build / work / progress) | `/issue-triage`, *The board* |
| Host memory (**not necessarily the binding figure**) | `sysctl -n hw.memsize` |
| Container-runtime memory and CPUs | `docker info --format '{{.NCPU}} cpus, {{.MemTotal}} bytes'` |
| Containers per stack, live | `docker ps --format '{{.Label "com.docker.compose.project"}}' \| sort \| uniq -c` |
| Live memory per container | `docker stats --no-stream --format '{{.Name}} {{.MemUsage}}'` |
| The fleet | Whatever this project's tooling exposes — a `Makefile` target, a script, or `git worktree list` + `docker ps` |
| Leaked networks (a ceiling below RAM, Compose-specific) | `docker network ls` — zero-container entries left over from removed stacks |
| Unstick a PR a chip's work conflicted with | `/resolve-pr-conflicts <index>` |
| Run this on a timer | `/loop 30m /triage-loop` |
| Get this session's own id (for chip callbacks) | `mcp__ccd_session_mgmt__get_session` (`session_id: "self"`) |
| A chip: title itself | `mcp__ccd_session_mgmt__set_session_title` (`session_id: "self"`) |
| A chip: message the callback session on finishing | `mcp__ccd_session_mgmt__send_message` |
| Clear a scoping backlog that's blocking groupability | `/ask-me-questions needs-scoping` |

## Output

**The board first** (`/issue-triage`, *The board*), then the capacity table from Phase 2 — the
arithmetic, not the answer. Then:

1. **Chips offered** — one line each: title, the group's indexes as links, the lead, the branch
   name, and the territory it owns.
2. **Deferred** — groups that lost the disjointness test, which selected group's territory they
   collided with, and that they are next in line rather than dropped. This is the section that
   makes a small fan-out legible instead of looking like an omission.
3. **Capacity left on the table** — slots the machine could carry that no disjoint group could
   fill, or slots the work wanted that the machine could not carry. Say which, and what would
   change it (reaping idle stacks, closing something, widening a grouping).
4. **Fleet** — what is running, what is reapable, and whether a leaked-network ceiling is in
   play.
5. **Still not handed out** — `blocked`, `needs-scoping` or claimed elsewhere, with the counts.
6. **Next iteration** — what has to change before another pass would offer anything new.

Every index, PR, branch, run and path is a link (`/issue-triage`, *Link everything you name*).

No narration of the phases, and no restating the tracker changes Phase 1 already reported. The
chips are the artefact.
