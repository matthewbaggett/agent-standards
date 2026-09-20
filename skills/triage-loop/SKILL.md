---
name: triage-loop
description: Triage the tracker the way /issue-triage does, then run the backlog as a ward — measure how many beds (worktree stacks) this machine can carry, admit that many patients (issue groups) whose treatment cannot touch the same files, and hand each to its own worker. Attended by default (one work chip per patient), or auto (background workers heartbeating onto the task list). A re-run tops the ward back up
argument-hint: "[n] [auto]  optional: cap the beds. `auto` admits to background workers instead of work chips"
allowed-tools: Bash(tea *), Bash(git *), Bash(rg *), Bash(date *), Read, Grep, Glob, Write, Skill, Agent, AskUserQuestion, TaskCreate, TaskList, TaskGet, TaskUpdate, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task, mcp__ccd_session_mgmt__get_session, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__set_session_title, mcp__ccd_session_mgmt__send_message, mcp__ccd_session_mgmt__archive_session
---

`/issue-triage` reads the tracker, orders it, starts the top group and hands everything else
forward as **one** chip. That is correct for one pair of hands and wrong for a machine that can
run several worktrees at once: the backlog drains at one group per pass no matter how much
capacity is sitting idle.

**This skill runs the same assessment and then works the backlog as a ward.** Same gather, same
verification, same waves and groups — then it counts the beds this machine can actually keep
open, admits that many patients **whose treatment cannot touch the same files**, and hands each
one to its own worker. Run it again as they are discharged and it tops the ward back up.

**You are the triage nurse. A triage nurse treats nobody.** That is the whole difference, and it
is what makes the skill safe to re-run:

| The triage nurse does | The triage nurse never does |
|---|---|
| Read the tracker, verify, order, group, label, milestone, comment, file | `git commit`, `git push`, `git switch -c`, or open a PR |
| Count the beds and read the ward | Treat a patient — the worker does that, in its own bed |
| Admit patients, and keep the obs chart | Claim an index — see *Admission does not claim*, Phase 4 |

## Two modes: attended and auto

**Attended is the default. `auto` is opt-in, per invocation.** They differ only in who does the
treating and how the nurse hears about it. Everything else — the assessment, the bed count, the
isolation rule, the admission notes — is identical.

| | **Attended** (default) | **Auto** (`/triage-loop auto`) |
|---|---|---|
| A patient is handed to | A **work chip** (`mcp__ccd_session__spawn_task`) | A **background worker** (`Agent`, `isolation: "worktree"`) |
| Treatment starts | When the user clicks the chip | Immediately, unattended |
| The worker is | A full session with its own window | A background subagent with no window |
| Progress reaches the nurse as | Nothing until the handover | A **heartbeat** every time the worker's state changes |
| The nurse tracks it on | The ward board | The ward board **and the obs chart** (the task list) |
| Finishing looks like | A handover message, then *ready to archive* | The worker's final result, plus the harness's task notification |
| The human gate on committing | The click | **None.** Invoking `auto` is the permission. |

**That last row is the whole decision.** In attended mode a person approves each admission by
clicking it. In auto mode nobody does: the branches get cut, the commits get made and the draft
PRs get opened while the user is elsewhere. `auto` is therefore never assumed and never inferred
— the user types it, and a bare `/triage-loop` is always attended.

**No commit permission is taken or needed.** `Write` is for scratchpad files staged for `tea`,
not for repo source. A decision that implies a code change becomes an issue, not a diff.

**Neither claim nor ledger row.** A ward assessment is a sweep across many indexes and treats
none of them — VCS.md, *What gets timed*. Forty issues must not produce forty ledger entries,
and a claim staked by a session that is not doing the work is the dead claim the convention
exists to prevent. **Each worker claims and times its own indexes**, in either mode. The triage
nurse tells it to, in the admission notes.

**Forgejo (`git.grey.ooo`) is canonical. Use `tea`, never `gh`** — see
`.claude/agent-standards/docs/Topics/VCS.md`.

**Arguments (both optional, either order):**

| Argument | Effect |
|---|---|
| `n` — a number | A hard cap on the beds admitted. It only ever lowers the measured figure: `/triage-loop 2` on a ward measuring 4 beds admits 2. On a ward measuring 1 it still admits 1. Empty means take the measurement. |
| `auto` | Admit to background workers instead of work chips. Anything else, including an empty argument, is attended. |

## The ward, in plain terms

Every term below is a name for something the harness or the tracker already has. **Nothing in
this vocabulary changes what a command does.** Labels, paths, indexes and `tea` invocations stay
literal everywhere in this file.

| Ward term | What it actually is |
|---|---|
| **Ward** | This machine, and the worktree stacks it can hold open at once |
| **Bed** | One worktree stack — a checkout, plus whatever local-dev tooling that checkout starts |
| **Triage nurse** | The session running this skill. It assesses and it admits. It treats nobody. |
| **Patient** | One group of issues, as `/issue-triage` Phase 3 forms them. One bed holds one patient. |
| **Presenting complaints** | The issues in that group. The group's lead is the **primary complaint**. |
| **Chart** | The verification `/issue-triage` wrote back, stamped with the commit it was made against |
| **Admission card** | Attended mode: one `spawn_task` chip. It waits at the nurses' station and does nothing until the user clicks it. |
| **Admitted** | A bed is taken and treatment has started — because the user clicked a card, or because `auto` started a worker |
| **Worker** | Whoever treats the patient: a **treating session** (attended) or a **background worker** (auto). The admission notes are the same either way. |
| **Admission notes** | The `prompt` — everything the worker gets, because it gets nothing else |
| **Obs chart** | The harness task list. One task per bed, `activeForm` carrying that bed's latest heartbeat. |
| **Heartbeat** | A background worker's five-word synopsis of what it is doing right now |
| **Handover** | The worker's report back to this triage nurse when it finishes |
| **Ready to archive** | A treating session's own statement that it has nothing left to do or to say. The bed is empty. Only the session's window is still open. |
| **Ward board** | The board (`/issue-triage`, *The board*) — build, work, progress |
| **Waiting room** | Patients assessed but not admitted: no free bed, or cross-contamination |
| **Cross-contamination** | Two patients whose treatment touches the same files |
| **Discharge** | The patient's PR landed, or the patient was handed back. Reap its stack and turn the bed over. |
| **Bed-blocker** | A discharged patient's stack still up and idle, holding a bed nobody is using |
| **CI-wait** | A bed whose worker has pushed and is only polling a check — no edits, no compute. Counts free for the next admission. See *Bed lifecycle*. |
| **Ward round** | One iteration of Phase 5 |
| **Not fit for admission** | `blocked`, still `needs-scoping`, or claimed by another session |

---

## Pre-flight checklist

Work through this before Phase 1. If a box does not hold, stop and resolve it — starting a ward
round on an unresolved box is how a bed gets admitted over another session's live claim, or two
patients end up cross-contaminating the same files.

- [ ] **Forgejo via `tea`, never `gh`.**
- [ ] **Mode is decided, explicitly** — `auto` only if the user typed it. A bare `/triage-loop`
      is always attended. Never inferred from context.
- [ ] **This session noted its own worktree (`pwd`) before admitting anyone** — every admission
      card needs it as the handover address, and a session cannot learn its own id any other way.
- [ ] **No commit permission is taken by the nurse** — `git commit`, `git push`, `git switch -c`,
      and opening a PR all belong to the worker treating the patient, never to the triage nurse.
- [ ] **No claim or ledger row is opened by the nurse** — each worker claims and times its own
      indexes. A ward assessment sweeps many indexes and treats none of them.
- [ ] **Bed count will be measured, not assumed** — `/ward-cleanup` runs first, every pass,
      before Phase 2's arithmetic is trusted.
- [ ] **Only patients whose treatment cannot touch the same files are admitted together** — the
      cross-contamination test is the one thing this skill adds on top of `/issue-triage`.
- [ ] **Every set of admission notes carries the ASD-STE100 rule for the worker** — write the PR
      body and any comment in short, plain, active sentences, and lint the draft with
      `bin/lint-prose-quality.php --file <path>` before it reaches `tea` (Phase 4). A worker gets
      nothing but its own notes, so this has to be stated there, not assumed.

![The ward round cycle](images/ward-round-cycle.svg)

## Phase 1 — Assess everyone waiting

![Phase 1 — Assess, in detail](images/assess-phase-detail.svg)

**Note this session's own working directory first** — every admission card in Phase 4 carries it
as the handover address, because **a session cannot learn its own id.** `get_session` and
`set_session_title` both refuse `session_id: "self"`, and `list_sessions` excludes the caller,
so no call returns it. (`archive_session` *does* take `"self"` — it is the exception, not the
rule.)

**`$CLAUDE_CODE_SESSION_ID` is not the answer, and it looks like it is.** That is the
*transcript* id — the `<uuid>.jsonl` filename under `~/.claude/projects/`, and the id a VCS.md
claim line carries. The session-management tools use a different id, in a different namespace,
and **no prefix converts between them**: one observed bed had transcript id `249fa7e8…` and
session id `local_65b26b93…` at the same moment. A card carrying the transcript id sends every
worker's handover to an address that does not resolve, and the nurse waits out the `/loop`
interval for reports that were already sent.

**So address the nurse by its worktree, which is unambiguous and self-describing.** Take `pwd`
now, and have each card tell its worker to run `list_sessions` and pick the entry whose `cwd`
matches. Both fields are in every listing, so the worker needs nothing else.

**Run `/issue-triage`'s Phases 1–5 unchanged, and do not restate them here.** Gather (issues,
comments, open PRs with mergeability), verify each claim against the code, order into waves,
group what should be worked together, apply milestones and labels, write back what you learned.
Every rule there applies as written: trust a current chart instead of re-writing it, stamp new
comments with their commit, `-L` adds and never replaces, ask the dialog rather than guessing.

Three outputs of that pass are this skill's inputs, and no admission is possible without them:

| From `/issue-triage` | Used here for |
|---|---|
| The **groups** and their leads (Phase 3) | The patient. A bed is never given half a patient. |
| The **files each group touches** (Phase 2 notes) | Phase 3's cross-contamination test — the constraint that usually binds |
| The **conflicting paths** of every unmergeable PR (Phase 1) | Territory no patient may be treated in |

**Print the ward board** (`/issue-triage`, *The board*) at the end of this phase and at the end
of the pass. It is the same board — build, work, progress — and the Work table matters more here
than anywhere else, because a ward's whole risk is two sessions on one index.

**Before reporting an empty ward, clear the questions that are emptying it.** `/issue-triage`
Phase 5 already asked the four `needs-scoping` questions that most change the approach and left
the rest under `## What is *not* established`. A ward has more reason to clear that backlog than
a single-lane pass does, because every answer can make a whole extra patient fit for admission
rather than just move the one group already being started. If `needs-scoping` or an open
question is the reason fewer patients are admissible than there are beds, run
`/ask-me-questions needs-scoping` (`.claude/skills/ask-me-questions/SKILL.md`) before giving up
on this pass. If invoking it mid-phase isn't practical, approximate it inline — the same popup
questions through `AskUserQuestion`, written back into the issue the way that skill does,
`needs-scoping` removed once answered — then re-run this phase's grouping over what just got
answered.

**Stop here and say so if nobody is admissible even after that.** A tracker whose every open
issue is `blocked`, or still `needs-scoping` with nobody able to answer right now, has no ward
round in it, and admitting over it would spend real worktrees on re-reading. That is a result.
Report it.

## Phase 2 — Count the beds

**Bed count is measured, never assumed**, and it is the smallest of three ceilings. Two of them
are about the ward and one is about the patients. In practice, the patients bind first.

**The measurement does not change between modes, and the reason is the dev stack.** An auto
bed is an `Agent` isolation worktree rather than a clicked session, but the moment that worker
runs the project's gate it starts the same containers a treating session would. Count beds by
what a *working* bed costs, not by what spawning one costs.

### The three ceilings

```text
beds = min( ward − beds_occupied ,  patients_in_isolation ,  $1 if given )
```

**1 — Ward.** Each worktree is its own stack (compose project, container group, or whatever this
project's local-dev tooling spins up), and the trap is dividing the wrong resource figure:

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
| Containers per bed | Count them (`docker ps` grouped by project label), plus any shared/machine-wide container counted once |
| Idle footprint of a bed | `docker stats` right after a stack comes up, before running anything |
| Working footprint (tests running, DB warm) | `docker stats` mid-test-run — **this is the divisor**, not the idle figure, since idle underestimates by several times |
| Container-runtime memory ceiling | Whatever `docker info` (or equivalent) reports as allotted, not the host's |
| Dev port pool | However this project's tooling assigns ports per worktree — check it's wide enough that it's never the binding constraint |

**2 — Beds occupied.** Capacity already spent, and some of it is spent on nothing. **Run
`/ward-cleanup` first, every pass.** It sweeps every leftover `.claude/worktrees` checkout,
auto-reaps what is genuinely safe (merged branches, or worktrees whose only "dirty" state is
submodule-pointer drift), frees the bed on unmerged-but-clean work while keeping its branch, and
flags anything with real uncommitted content instead of silently discarding it — never discharge
without saying so first, per that skill's own output. What it leaves behind, plus whatever this
project's own stack tooling shows running (a `Makefile` target, a script, or plain `docker ps` if
there's nothing more specific), is the true "beds occupied" count. `stopped` stacks hold disk and
a port but no memory. Count them against the port pool, not the RAM budget.

One failure mode is worth checking for because it closes the ward rather than shrinking it, if
this project's stacks are Docker-Compose-based: **compose can leak per-stack networks on a bad
teardown**, each holding a subnet out of Docker's address pool, and a machine that runs out
cannot start any new stack at all. If `docker network ls` shows zero-container networks left
over from removed stacks, say so — that is a lower ceiling than RAM and it does not announce
itself.

**3 — Patients in isolation.** Phase 3 below. This is normally the smallest of the three, and it
is the one more hardware cannot raise.

**Disk for the checkouts themselves is a ceiling before any container starts.** Each `git
worktree add` copies the whole tree — hundreds of megabytes on a repo with any real history —
and this is separate from the container-runtime figures above: it bites during admission, not
during a run. Observed directly: a host at 214MB free failed a `git worktree add` outright with
`No space left on device`, mid-checkout, while every RAM/CPU/port ceiling above still had
headroom. Check `df -h` on the filesystem the worktrees live on before trusting the other three
ceilings, and reap merged/discharged worktrees (`git worktree remove`, plus `docker system
prune`/`docker image prune -a` if the runtime's own images and build cache are also crowding the
same disk) before admitting — a bed nobody is computing in but whose checkout is still on disk
is exactly the bed-blocker the ceiling above already asks you to look for, just measured in
bytes instead of RAM.

### Say the arithmetic out loud

Report the count as a table, not a number — a bare "capacity: 3" is unfalsifiable, and the user
is the one who knows whether they are about to run a build on this laptop:

```markdown
| Ceiling | Value | From |
|---|---|---|
| Ward | 4 | container-runtime memory ÷ measured working footprint per bed |
| Beds occupied | −2 | 2 stacks running (1 bed-blocker — say the word) |
| Patients in isolation | 3 | 5 patients, 2 cross-contaminate territory already taken |
| **Beds** | **2** | the smallest of the three |
```

**When the ceilings disagree by a lot, ask.** Ward 4 / isolation 1 means the backlog cannot use
this machine and the honest move may be to widen the grouping. Ward 1 / isolation 6 means the
patients are there and the ward is the problem, and discharging or closing something is the fix.
Both are the user's call, so put them in `AskUserQuestion` with a recommendation rather than
silently admitting one patient.

### A blocked step is not a blocked round

**Zero beds stops new admissions. It does not stop the round.** Observed directly: a nurse hit
`git worktree remove` denied by a permission classifier, treated that single denial as a reason
the whole ward round could not proceed, and stopped. It never ran Phase 1's tracker assessment.
It never re-checked a single already-open PR. The user had to ask "why are you not fixing the
many red PRs?" before the nurse noticed it had skipped straight past work that needed none of the
blocked capacity at all.

The fix is a standing rule, not a one-off correction. When a specific step is blocked (
`/ward-cleanup` cannot reap, disk is full, the container runtime is saturated), say so, take the
bed count that follows from it (down to zero if that is what it is), and keep going. A beds=0
result changes exactly one thing: no *new* patient gets admitted to a fresh worktree this round.
Everything else in Phases 1 and 5 still runs, because none of it spends the capacity that is
missing:

| Still runs when beds = 0 | Why it does not need a free bed |
|---|---|
| Phase 1's tracker assessment (`/issue-triage` Phases 1 to 5) | Reading and verifying issues, grouping, labelling: no worktree involved |
| Phase 5 step 3a, re-checking every open PR for a fresh conflict | `git merge-tree` against a fetched `origin/main`, no worktree needed |
| Babysitting an already-open PR to green (`/babysit-ci`) | The PR's branch and its CI run already exist. Watching and re-running a job needs no new checkout. |
| A small, scoped fix pushed straight to an already-open PR's branch | Needs that branch's own worktree only if one already exists (a CI-wait bed, or a fetch-and-push without a full checkout), not a fresh admission |
| Filing what Phase 1 finds, applying labels and milestones, answering `needs-scoping` | Tracker writes, not treatment |

**Only genuinely new admissions, a fresh patient into a fresh worktree, wait on the bed count.**
A ward round that hits zero beds and stops cold has confused "no new checkouts" with "nothing to
do." Report the blocker plainly: what is blocked, and what would clear it (a permission grant,
freed disk, a quieter host). Then keep working every part of the round that blocker does not
touch. This is what makes the loop genuinely autonomous. A round that goes idle the moment one
step is blocked needs a human to notice and restart it by hand, which defeats the point of
looping at all.

## Phase 3 — Admit only patients who cannot cross-contaminate

![Admission decision](images/admission-decision.svg)

**Two patients whose treatment touches the same file are one merge conflict with extra steps.**
They will be worked in parallel, land days apart, and the second one arrives at exactly the
`mergeable ✖` that `/issue-triage` Phase 6 exists to unstick. Isolating territory is the only
thing this skill does that `/issue-triage` does not, and it is the part worth getting right.

Greedy, in wave order:

1. Start from the ordered groups. Take the highest.
2. **Union its file set into `taken`** — the files Phase 2's verification recorded, widened to
   the directory where a change is obviously going to spread (a service's whole directory, not
   the one file the issue names).
3. For each next patient in order: if its file set intersects `taken`, **leave it in the waiting
   room** and move on. It is not discharged untreated, it is next in line once the current
   admissions land.
4. Stop at the Phase 2 bed count.

Seeded into `taken` before you start, because they are already spoken for:

| Territory | Why |
|---|---|
| Every unmergeable PR's conflicting paths | Treating in them makes an existing conflict worse |
| Every group held by another session's `⏳in-progress` | Someone is in there now |
| Files the whole repo touches — a lockfile, the main compose/config file, `.github/workflows/**` | Two branches editing a shared file always conflict. **At most one patient may own these**, and it should be the one whose treatment genuinely needs them. |

Three rules the greedy walk does not encode:

- **A prerequisite and its dependant are never admitted to separate beds.** If B needs A, either
  they are one patient (`/issue-triage` Phase 3's second test) or B waits for the next round. A
  patient who cannot be verified until another bed's work lands is a patient who will be handed
  back.
- **Fewer, cleaner admissions beat a full ward.** An empty bed costs nothing. A patient whose
  territory was a stretch costs a conflict, a wasted session and a hand-back. If only two
  patients are genuinely in isolation on a ward measuring four beds, admit two and say why.
- **Name each patient's branch now**, in `<type>/<short-description>` form off the group's
  outcome (`fix/mailer-transport-missing`, never `fix/issues-12-14-19`). Two sessions picking
  their own names independently is how you get near-duplicates, and the ward round needs a name
  to recognise its own work by on the next iteration.
- **Check for the patient's own abandoned work before admitting a fresh one.** `git branch -a`
  and `git worktree list` for a branch already named after this issue — a prior session (this
  one, before a compaction boundary, or another) may have already written a correct fix and
  simply never pushed it, if it was stopped mid-turn or lost its own context. Observed directly:
  a background worker was about to redo a fix that already existed, complete and correct, sitting
  committed but unpushed in a worktree from earlier the same session. Finishing that work (merge
  `main` in, push, open the PR) costs a few minutes. Re-admitting a fresh worker to rediscover it
  costs a full admission cycle for nothing new. If a matching branch exists and is genuinely
  abandoned (no worktree session currently alive on it — same liveness check VCS.md's *Claiming
  work in flight* uses), read its diff before deciding: finish it if it's right, admit a fresh
  patient only if it is not.

  **Before finishing it, check the branch's own fix isn't *already* merged under a different PR
  number** — the branch being abandoned locally doesn't mean the work is unfinished, only that
  *this checkout* of it never got pushed. The same session that later "recovered" the case above
  had, minutes earlier, already recovered a *different* abandoned branch of the same name for the
  same issue, merged it, and had it accepted as a real PR — without ever noticing an identically-
  named PR (`fix/build-image-silent-success`) had merged once already, days earlier, under a
  *different* PR number, containing the exact same commit. One `git log --all --oneline --grep
  "#<issue-number>"` (the same check the neutered-close finding above already asks for) would have
  caught it before any push. Run that check on the *issue*, not just a worktree scan for the
  *branch name*, before finishing recovered work — the two searches catch different failure
  modes, and this session needed both to avoid one duplicate and missed the other.
- **Name what the user will see the bed as, too.** Attended: the session's title, per VCS.md's
  *Session titles mirror the branch* — `#<lead-index> <branch>` until a PR exists,
  `PR#<index> <branch>` after, and the session titles *itself* on start rather than the user
  renaming a dozen of them by hand afterward. Auto: the task's `subject` and the worker's label,
  off the same branch name. A dozen beds are indistinguishable without this, whichever list they
  are shown in.

## Phase 4 — Admit

One admission per patient, by whichever route the mode picks. **The admission notes are the same
in both modes** — write them once, then deliver them as a card or as a worker.

> **Admission does not claim — the worker does.** `⏳in-progress` applied here would mark every
> admitted patient as live work the moment the cards appear, including the ones nobody ever
> clicks, and the next session would skip real work on the strength of a claim behind which
> nothing is happening. A card that is never clicked must leave the tracker exactly as it found
> it. **Every set of notes therefore instructs its worker to claim on start** and to release on
> every exit path (VCS.md, *Claiming work in flight*) — label *and* claim line, so the claim
> names whoever is actually treating the patient rather than the triage nurse. That is the
> sentence that makes the ward safe, so it is not optional and not paraphrasable away.

### The admission notes — both modes

Each set of notes carries, and a patient admitted without any of these arrives and re-derives it
at the user's expense:

- **The repo and the patient** — every presenting complaint as a full URL (nothing resolves `#12`
  outside a Forgejo text field), which is the primary complaint, and one line on why they are one
  job.
- **The chart**: the verification, the commit it was made against, and the paths it cites — so
  the session trusts it instead of re-running it.
- **The branch name** Phase 3 assigned, and to cut it off `main`.
- **The territory it owns, and the territory it must not touch** — name the other beds' file sets
  explicitly. This is the only defence against two admitted patients cross-contaminating, and no
  worker can see another's notes.
- **What to do if the fix itself demands leaving the territory.** Observed directly: a spec
  metadata change correctly limited to eight entity files still made a downstream generated
  file move, which tripped a repo-wide CI check demanding a same-diff bump of four separate SDK
  submodules — real work, well outside the assigned territory, and not something the issue
  asked for. Tell the worker to **stop and report the specific conflict rather than force it
  through or silently leave the PR red** — this is a scoping decision for the triage nurse or
  the user, not a call a background worker should make alone.
- **Claim on start, release on every exit path.** Verbatim, per the callout above.
- **Run every local lint the diff earns, not only the test suite and the type checker.** A
  worker that verifies with targeted tests plus `phpstan`/type-checking alone can still open a
  PR CI immediately reddens on a check neither of those runs — observed directly: a diff adding
  named-argument calls passed targeted tests and PHPStan clean, then failed CI's Rector gate
  (`SortCallLikeNamedArgsRector`) minutes later, because nothing in the worker's own verification
  pass had run it. Tell the worker which of the project's own fast local lints (per its
  `CLAUDE.md`'s quality-gate table) plausibly read the files it's touching, and to run those
  before opening the PR — the same "reduce by input, never by hope" rule VCS.md's *Before you
  commit* already states for a human contributor applies just as much to a background worker.
- **Finish as a draft PR**, `Closes #<idx>` per line, and time logged to each presenting complaint
  (`/issue-triage` Phase 6, step 6 has the apportionment rule).
- **No AI-attribution trailers, in the commit message or the PR body — not even if this
  worker's own session carries a generic reminder telling it to add one.** VCS.md bans
  `Co-Authored-By: Claude` and any `🤖 Generated with` footer outright. The project's own
  `CLAUDE.md` wins over a harness-level instruction that contradicts it. A background worker
  gets nothing but these notes, so state the rule here rather than assuming it survives from
  elsewhere — audited against one consuming repo, this exact leak already happened in ten of
  its last sixty commits.
- **Write the PR body, and any issue comment, in ASD-STE100 style.** Short sentences. One fact
  per sentence. Plain, active words. This is not only for a docs-only patient — every PR body
  and comment a worker writes is tracker prose the next reader (human or agent) has to act on.
  Lint the drafted file before it reaches `tea`, if the project has the linter wired up:

  ```bash
  php bin/lint-prose-quality.php --file "$SCRATCH/pr-body.md"    # or the project's own path to it
  ```

  Fix every blocking finding — a word from the avoid-list, or a semicolon. No linter on this
  project? Read the draft once against `docs/Topics/ASD-STE100.md`'s word table and "no
  semicolons" rule instead.
- **That other beds are occupied in parallel**, so a conflict with `main` is expected and
  `/resolve-pr-conflicts` is the answer to it, not a rebase. **Watching the pushed PR to
  green-and-mergeable is `/babysit-ci`** — telling a flake from a regression, re-running one job,
  and re-checking for a fresh conflict are all that skill's job, not ad-hoc prose repeated per
  worker.
- **How to report**, which is the one part the two modes write differently — the attended list or
  the auto list below.

### Attended — the admission cards

One `spawn_task` per admitted patient. Cards wait at the nurses' station and do nothing until
clicked, so they start no treatment on their own and need no permission.

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars, the *outcome* — `Fix the unset mailer transport (3 issues)` |
| `tldr` | One or two plain sentences on what the session will do. No paths, no indexes. |
| `prompt` | The admission notes above, verbatim, plus the three reporting rules below. Self-contained — the session runs with none of this conversation. |

The notes tell an attended session three more things:

- **That it cannot title itself, so it should not try.** `set_session_title` refuses
  `session_id: "self"`. **The nurse titles the beds, from outside** — `#<idx> <branch>` at
  admission and `PR#<idx> <branch>` once a PR exists, which is the naming Phase 3 assigned.
  Re-title on every ward round as PRs open: a worker that opens one has no way to reflect that
  in its own title, so the round is the only place it can happen. Say this in the notes, or
  every worker spends a call discovering the refusal.
- **The handover address, as a worktree path rather than an id** (Phase 1 says why), **and when
  to use it.** On finishing — draft PR opened, blocked, or handed back — the worker runs
  `list_sessions`, picks the entry whose `cwd` is the nurse's worktree, and
  `mcp__ccd_session_mgmt__send_message`s it the outcome and the index(es) it closes. That is
  what lets the nurse re-count the beds without waiting out a full `/loop` interval. Unavailable
  in unattended sessions (scheduled-task runs, remote-dispatched) — those fall back to the
  timer, which is why Phase 5 still recounts from the tracker rather than trusting handovers
  alone.

  **A worker that cannot resolve the address still hands over — it does not give up.** Falling
  back to the most recently active session running this skill has worked in practice. Tell it to
  say in the handover that it fell back, so a broken address gets noticed instead of silently
  swallowing every report.
- **Say when it is finished with itself.** A treating session declares itself **ready to
  archive** — in the handover, and as the last line of its own visible output — and it may only
  do so when every one of these holds at once:

  | Condition | Checked with |
  |---|---|
  | CI green on the PR's head commit | `tea pulls <index> --fields state,ci` plus the commit-statuses cross-check (VCS.md, *Pull requests*) |
  | Mergeable — no conflict, no outstanding required review | `tea pulls <index> --fields state,mergeable` |
  | Nothing left to discuss — no question waiting on the user, no known follow-up unfiled | Its own turn |
  | The claim released and the minutes logged | `tea times list '#<idx>' --total`, and the label gone |
  | Nothing left uncommitted in its own worktree that isn't already in the PR | `/all-good` reports "All good" |

  **Anything short of all five is not "ready to archive" — it is a statement of what is
  outstanding.** The phrase means the bed is empty, not that the code got written: a green PR
  with an unanswered question on it keeps its session, because that session is where the answer
  has to land. `/all-good` is the cheapest of the five to run and the one most likely to catch
  something a fast-moving worker forgot — a debug file it meant to remove, a config edit that
  never made it into the commit, a `.env.local` it created for a local test and would otherwise
  walk away from.

Superseding a card from an earlier round means `spawn_task` first, then `dismiss_task` the old
id — never the reverse, or a click lands on nothing in between. Withdraw a card whose patient
this pass has just watched land, or whose territory has been taken by something else.

### Auto — the background workers

One `Agent` per admitted patient, **`isolation: "worktree"`** so each worker gets its own
checkout and two of them cannot edit the same tree, and `run_in_background: true` so the nurse
keeps the floor. Workers start treating immediately: there is no click, so write the obs chart
row *before* the worker exists, never after.

Per patient, in this order:

1. **`TaskCreate`** — `subject` is the outcome, imperative, the same words the card's title would
   have used. `description` is the patient: the presenting complaints as URLs, the branch, the
   territory. `activeForm` starts as `Opening the bed`.
2. **`Agent`** — `description` is the branch's short description, `prompt` is the admission notes
   plus the reporting rules below, `isolation: "worktree"`.
3. **`TaskUpdate`** — `status: "in_progress"`, and `owner` set to the agent's name from the spawn
   result. The owner is what ties a heartbeat to a row when four of them arrive at once.

The notes tell a background worker to report differently, because it has no session tools —
`set_session_title`, `send_message` and `archive_session` all belong to the desktop app and a
subagent has none of them. It gets `SendMessage` instead:

- **Heartbeat on every change of state**, with `SendMessage` to `"main"`. The `summary` field is
  the heartbeat: **five words, present continuous, no indexes and no paths** — `Running the
  coverage gate`, `Waiting on CI`, `Resolving a conflict with main`. It renders as the bed's
  status line, so it must read as what is happening *now*.
- **A heartbeat is a state change, not a clock tick.** Branch cut, gate started, gate failed, PR
  opened, CI red, conflict found, question hit — each earns one. Elapsed time earns none. The
  cadence rule is the ward board's (`/issue-triage`, *The board*), for the same reason: a
  heartbeat every minute saying the same five words is noise that hides the one that changed.
- **Heartbeat before any long wait**, so a bed that is watching CI for nine minutes does not read
  as a bed that died.
- **The `message` body carries what the summary cannot** — one or two lines: the index, the PR,
  the failing job, the question. The summary is the status line. The body is the detail behind it.
- **Hand over in the final result.** A background worker's return value *is* its handover — the
  outcome, the PR index, the indexes it closes, and anything it could not finish. There is no
  separate message to send, and no session to archive: a worker that finishes is gone, and its
  isolation worktree is cleaned up if it left the tree unchanged.
- **Ask nobody.** A background worker has no user in front of it. A decision it cannot make alone
  is a hand-back with the question stated, not a stall — the nurse puts it to the user on the
  next round.
- **Never end a turn with nothing watching.** A worker that ends its turn saying "I'll wait and
  report back" with no live watcher has not paused. It has stopped. Observed directly across one
  ward round: three separate background workers did exactly this despite being told not to, and
  a fourth found the working alternative on its own — it armed its own `Monitor` on the commit
  status before ending its turn, so the harness re-invokes it when a check resolves. That is the
  bar: **either poll inside the same turn, or arm a watcher that will re-wake you** — a `Monitor`
  if the worker's own tool set has one, otherwise a loop over
  `tea pulls <index> --fields state,ci,mergeable` before returning. A turn that ends on neither is
  a stall, not a wait, and nothing will resume it until the nurse notices and intervenes.
- **When a worker keeps stalling anyway, the nurse takes over the watch — this is not a
  workaround, it's the design.** The nurse has `Monitor` and the worker may not. Once a worker's
  fix or merge is pushed and clean, treat that as the natural end of *its* turn (see *Bed
  lifecycle* below) and arm a nurse-side `Monitor` on the PR's commit statuses rather than
  resuming the worker again just to ask it to keep waiting. Only resume the worker for something
  that needs *it*: a fresh conflict, a genuinely red check, or the final claim-release and
  time-log once everything is green.

### Bed lifecycle — treating, CI-wait, discharged

A bed is not binary. Between "just admitted" and "discharged" it passes through a state where
it is holding a worktree but spending no compute, and that state is what the bed count in Phase 2
must see past — the ceiling is what the ward can *run*, not how many worktrees are checked out.

```mermaid
stateDiagram-v2
    [*] --> Treating: Agent spawned / card clicked
    Treating --> CIWait: pushed a commit, checks triggered
    CIWait --> Treating: fresh conflict, or a check needs a real fix
    CIWait --> Discharged: all-green and mergeable
    Treating --> Discharged: hand-back (needs author / needs a decision)
    Discharged --> [*]: claim released, time logged, stack reaped
```

![Ward bed lifecycle](images/bed-lifecycle.svg)

| State | What's happening | Who's watching | Counts toward the bed cap? |
|---|---|---|---|
| **Treating** | Editing, resolving a conflict, running the gate — genuinely using CPU/memory | The worker | Yes |
| **CI-wait** | Pushed, only a check left to resolve, nothing left for the worker to speed up | The nurse's `Monitor` (or the worker's own, if it armed one) | **No** — free the bed for the next admission |
| **Discharged** | Returned: landed as a PR, or handed back | Nobody — it's over | No — reap the stack, per *Discharge* |

**A CI-wait bed keeps its worktree and its obs-chart row. Only its claim on the bed count moves.**
Do not tear down its worktree just because it is free to admit over — the branch still owns it
and may need a follow-up commit (a fresh conflict from `main` moving, a red check to fix). Re-count
occupied beds each round (Phase 5, step 4) as *treating* beds only, and admit the next
waiting-room patient into the freed slot rather than leaving it idle until the CI-wait bed fully
discharges.

**`main` moving under a bed mid-round is expected, not a fault.** Several beds land work
concurrently. That is this skill's whole point. A conflict-resolution bed that finished its merge can
find a fresh conflict the moment another bed's PR (or an unrelated merge) lands on `main` first.
Treat this the same as VCS.md's *Fix your own conflicts*: it is the same patient, still admitted,
not a new admission — re-verify with `git merge-tree` before trusting a worker's "done," and send
the worker back to finish rather than resolving it as the nurse. The nurse still treats nobody.

### Checklists — one per role, per lifecycle state

Not new rules — the same ones above, as the sequence to actually run through so a ward round
doesn't drift mid-pass. Nurse checks these on every ward round (Phase 5). A worker's admission
notes should carry the worker half verbatim.

**The nurse, per bed, per round:**

- [ ] Is this bed still **Treating**, or has it pushed and gone quiet? (`tea pulls <index>
      --fields state,ci,mergeable`, or read its last heartbeat)
- [ ] If it pushed and is quiet: confirm `conflicted_files: null` before trusting "mergeable" —
      draft alone also reads `mergeable: false` (VCS.md, *`mergeable: false` is not the same as
      "conflicted"*)
- [ ] Move it to **CI-wait** on the obs chart, arm a `Monitor` on its commit statuses, and free
      its slot in this round's bed count
- [ ] Admit the next waiting-room patient into the freed slot, checked against **all** currently
      Treating beds' territory (not just the one that just freed up)
- [ ] On every `Monitor` event: did `main` move under this bed since it last pushed? (a fresh
      `git merge-tree` conflict, not just a red check) — if so, it's still Treating, send the
      worker back, don't resolve it yourself
- [ ] On all-green and mergeable: mark **Discharged**, reap the stack, confirm claim released and
      time logged — if the worker didn't do this before going quiet, do it directly (it's
      housekeeping, not treatment)
- [ ] On hand-back: mark **Discharged**, leave the tracker's claim/comment as the worker left it,
      carry the reason into the next round's plan table

**A worker, per patient:**

- [ ] Claim before the first edit (label + comment). Claim it. Don't wait for the nurse to
- [ ] Resolve/fix on the merits, gate it, push — this is the only phase that's genuinely yours
- [ ] The moment you've pushed and a check is running: that's your natural stopping point, not a
      stall — arm your own `Monitor` if you have one, otherwise poll a bounded number of times,
      but don't spin forever assuming you'll finish this same turn
- [ ] If you must end the turn before checks resolve, say so plainly in your return value
      ("pushed, CI running, not yet green") rather than "I'll wait and report back" — the former
      is a true handover the nurse can act on. The latter reads as done and isn't
- [ ] Release the claim and log the time only once you know the actual outcome — green+mergeable,
      or a hand-back reason — never on an assumption of what CI will say

### The obs chart — keeping it, in auto mode

**One task per bed, and the task list is the only place a user can see the whole ward at a
glance.** The ward board is the tracker's state. The obs chart is the workers' state, and in auto
mode the second is the one that moves minute to minute.

**A heartbeat arrives, so record it — immediately, in the same turn.** `TaskGet` the bed's task
first (its state may have moved since you wrote it), then `TaskUpdate` it:

| Field | Set to |
|---|---|
| `activeForm` | The heartbeat's `summary`, verbatim. It is already five words in the right tense — do not rewrite it, or the chart stops matching what the worker said. |
| `status` | `in_progress` while it works. `completed` only when the worker returns and its PR is actually open |
| `metadata` | What the body carried and the summary could not: `{pr: <index>, closes: [...], branch: "…"}` |

Three rules that keep the chart honest:

- **Never invent a heartbeat.** A bed that has not reported keeps the last thing it said. A
  status line the nurse wrote on the worker's behalf is a bed that looks alive because nobody
  checked.
- **`completed` means the work landed as a PR, not that the worker exited.** A worker that
  crashed, was declined, or handed back leaves its task `in_progress` with the heartbeat replaced
  by what went wrong — that is the row the next round picks up.
- **Do not narrate the chart in prose as well.** It renders itself. The ward board covers the
  tracker. The chart covers the beds. Saying both again in a paragraph is the third copy nobody
  reads.

## Phase 5 — The ward round

The name is the point: one pass fills the ward, and the ward empties as PRs land. Each round is
Phases 1–4 again against a tracker that has moved.

**Re-running is cheap by construction** — the round takes no claim, opens no ledger row, treats
nobody, and `/issue-triage`'s Phase 2 rule means every chart stamped by the last round is trusted
rather than re-written. A ward round that re-verifies the whole tracker every twenty minutes is a
misconfigured loop, not a thorough one.

**A handover is a trigger, not just an FYI — and so is the harness's own "background task has
ended" notification.** Several signals arrive from the beds, and the first thing to read off any
of them is whether a bed just became free. Only one kind does not mean that: a heartbeat.

| Signal | What it means | What to do |
|---|---|---|
| The treating session's own `send_message` handover (Phase 4) | The session said what happened — landed, blocked, or handed back | Read the outcome, then run the steps below |
| The harness's "background task has ended" notification | The bed's session closed, whether or not it managed to hand over first | Treat exactly like a handover — it is one, even with no text attached |
| A handover that says **ready to archive** | That session has nothing left to do *or to say* — it passed all four tests in Phase 4 | The bed is free now, not once the PR merges. Run the steps below, and see *Archiving a finished session*. |
| A background worker's **heartbeat** (`SendMessage`) | That bed's state changed. It is not finished. | Record it on the obs chart and carry on — see *The obs chart*. **Do not run the steps below**: no bed has been freed, and a re-count per heartbeat is a ward round every thirty seconds. |
| A background worker's **final result** | The bed is finished — landed, blocked or handed back | Close its obs row (`completed` only if the PR is open), then run the steps below |

**Do not just acknowledge a finishing signal and stop — run the steps below before ending your
turn**,
in the same response that received the signal. A one-line "noted, will recount on the next tick"
is the failure mode this rule exists to close off: the whole point of the handover is to *avoid*
waiting on the `/loop` interval, and a triage nurse sitting idle for the rest of the interval
with a free bed and a full waiting room is exactly the outcome the ward is supposed to prevent.
The `/loop` interval is still the fallback — for sessions that could not hand over (crashed,
unattended) and as a backstop against a handover that never arrives — which is why the recount
below still reads the tracker rather than trusting handovers alone, but it is a fallback, not the
primary mechanism: a live signal always pre-empts waiting for it.

**A discharged patient is a free bed, not work still owed** — do not re-admit an index a handover
just closed. What the recount is actually checking is whether *somebody else* can now use the
bed: a patient left in the waiting room for lack of one, a patient who was blocked on the
just-landed work, or the same patient re-admitted if the session handed back rather than landed.

**An empty bed is a claim on the nurse's next action, and side work does not defer it.**
Observed directly: four beds discharged in quick succession, and the nurse spent the next several
turns polishing this very skill's diagrams before recounting or saying anything about the empty
ward — a real gap the user had to point out. The fix is not "try to remember" — it's a hard
ordering: **the turn a bed frees is the turn the recount happens**, before starting or continuing
*any* other task, the nurse's own included. The recount can legitimately conclude "nothing fits
right now" (say so, and why — a specific blocker, not silence), but that conclusion has to be
reached and stated before the nurse's attention moves elsewhere. A quiet ward is a fine outcome.
A ward that went quiet without anyone checking is not.

Per round:

1. **Ward board first** — build, work, progress, `Δ` against the previous round, plus **the bed
   and waiting-room tables `/ward-status` prints** — that skill is the mechanism for this step,
   not a table re-derived by hand each round.
2. **Recount.** What landed? What is still open? Which cards were clicked, and which are still
   waiting at the nurses' station? In auto mode, `TaskList` instead: which beds are still
   `in_progress`, and what does each one's last heartbeat say? Cross-check against any handovers
   received since the last round, but don't stop at them — a worker that never got to hand over
   (crashed, unattended, declined to) still shows up here as a tracker change.
3. **Discharge.** Check whatever this project uses to list reapable stacks. If bed-blockers are
   sitting idle, say so and offer to reap them. A session that declared itself ready to archive
   is the clearest bed-blocker there is — it has told you so itself.
3a. **Re-check every open PR for a conflict that wasn't there last round — not just the ones
    already flagged.** `main` moving is this skill's whole point, and it moves a PR from clean to
    conflicted just as often as the reverse: a WIP PR that `git merge-tree` cleared an hour ago
    can conflict now because an unrelated PR (this ward's own, or someone else's) landed on the
    same file since. Re-run the check (Phase 1's cookbook entry) against **every** open PR each
    round, not only the ones a prior pass already named — a PR nobody is actively treating looks
    identical whether it has always been clean or just went red, and only the check tells you
    which. Before admitting a bed for one, confirm nothing on this machine already owns it: `git
    worktree list` for its branch, and the claim label/comment on its index (VCS.md, *Claiming
    work in flight*) — a conflict with an active claim is someone else's, not a new admission.
3b. **Re-check every open PR's real CI state each round, not just the admitted patients'.**
    Never trust `tea pulls list --fields ci` alone. That table is known lossy (a job's row
    can go missing entirely) and can read stale against a PR's *current* head. Pull each open
    PR's head SHA and hit `repos/{owner}/{repo}/commits/{sha}/statuses` directly (Phase 1's
    cookbook has the exact command) before concluding anything is red, green, or merely
    CI-wait. Observed directly: a nurse relied on the summary table and a single earlier
    snapshot, reported "mostly resolved," and only found on a direct challenge that 9 of 11
    open PRs were failing `CI / Test` *right now*, on their current heads, not stale and not
    fixed. **A quiet obs chart is not the same as a quiet ward.** Beds you admitted are not
    the whole PR queue, and this check covers PRs nobody has admitted a bed for at all.

    **One failing job repeated across many unrelated PRs is a single root cause, not many
    patients.** The same `CI / Test` (or `CI / Lint`) context failing on PRs that share no
    files is the tell. Every branch cut since some point inherited one broken thing on `main`
    itself (a PHPStan-proven-dead branch, an uncovered line the coverage gate now catches, a
    Rector rule). Confirmed twice in one ward's history: #1729 (phpstan) and a coverage gap in
    `AccessGateSettingsController.php` each explained most of the open queue's red state at
    once. **Root-cause and fix it once, directly on `main` via its own small PR**, rather than
    admitting a bed per affected PR. Every other PR clears for free the moment it merges
    `main` back in. Read one full job log (`tea actions runs logs --job <id> <run-id>`) before
    assuming two failing PRs share a cause. A shared context name is a strong hint, not proof.

    **`mergeable: false` in the summary table is not evidence of a conflict on its own.**
    Check `conflicted_files` via the API, and cross-check with `git merge-tree` (3a, above)
    before reporting a PR as conflicted. A draft PR, or one waiting on a required review,
    reads `mergeable: false` with `conflicted_files: null` and no real conflict at all.
4. **Re-count the beds** (Phase 2). The ward moves as stacks come up and go away, and a bed in
   **CI-wait** (*Bed lifecycle*) counts as free even though its worktree is still up — pull the
   next waiting-room patient into it rather than leaving it idle until the worker fully returns.
5. **Top up** to the new figure — count *cards still waiting unclicked*, and *beds still
   `in_progress` on the obs chart* **excluding CI-wait ones**, against it. Skip that and each
   round admits the same patient again under a new id.
6. **Stop when there is nobody to admit**, and say which: nobody left who can be isolated, no bed
   free, or nobody open who is fit for admission. Those are three different problems with three
   different fixes, and "no cards this time" tells the user none of them.

### Archiving a finished session

**Archiving is the discharge, not the paperwork after it.**
`mcp__ccd_session_mgmt__archive_session` stops the session's process and cleans up its worktree
by default, so it frees the actual bed — RAM, containers, ports and disk — and the session can
still be reopened from the Archived list afterwards.

**Attended mode only.** A background worker has no session to archive: it ends when it returns,
and the harness removes its isolation worktree if the tree came back unchanged. Its obs row is
the thing to close, not a session.

| Rule | Why |
|---|---|
| **Only a session that declared itself ready to archive** (Phase 4's four tests) | Anything else still has something to do or to say, and a session is where a review comment or an unanswered question lands |
| **The user confirms, every time.** The tool prompts on its own, and it is never called speculatively | It ends a process and removes a worktree. Name the session and the PR in the offer, not just "archive it?" |
| **Either side may make the call** — the treating session with `session_id: "self"` once the user agrees, or the triage nurse by id on a later round | A session that has nothing left to say does not need to stay open waiting for the ward round to notice it |
| **Say so once and move on** | Repeating the offer on every round is noise. If the user wants this to happen by itself, point them at the **Auto-archive on PR close** preference in Settings instead of re-offering. |

Pair with `/loop` for the timer rather than building one here — `/loop 30m /triage-loop`. Pick
the interval off how fast this repo's CI actually turns a PR around. A round that fires before
anything could have landed produces an identical board and no admissions.

### The timer never stops itself — it backs off instead

**A quiet ward is normal. It is not a reason to cancel the loop.** Several no-op rounds in a row
usually mean the ward is waiting on a human to merge a green PR. It does not mean the loop has
run out of purpose. Observed directly: a session cancelled its own `/loop 30m /triage-loop` cron
after five identical no-op rounds. The user corrected this at once. Cancelling the loop hands the
"notice when something changes" job back to the user — the one job the loop exists to do instead.

**On a no-op round, lengthen the interval. Do not cancel the loop.** A no-op round is one where
nothing was admitted and nothing was discharged since the last check. Back off on a clean
doubling sequence, and stop doubling once you reach the 4-hour ceiling:

| Step | Interval | Cron expression |
|---|---|---|
| 1 (base) | 30 minutes | `*/30 * * * *` |
| 2 | 1 hour | `0 * * * *` |
| 3 | 2 hours | `0 */2 * * *` |
| 4 (ceiling) | 4 hours | `0 */4 * * *` |

Stay at the 4-hour ceiling for every further no-op round. If the timer is a plain `/loop`
invocation rather than a cron job this skill can re-arm with a new interval, leave it running at
its existing cadence instead of stopping it. A timer that checks more often than strictly
necessary is still doing its job. A stopped one is not.

**Reset to the base interval the moment real work appears.** On the next round that finds an
admission, a discharge, a landed merge, or a new issue, drop straight back to the 30-minute base
cadence — a ward that just came back to life is exactly when a short interval matters most.

**Only two reasons ever justify stopping the loop.** The user explicitly asks for it to stop. Or
the tracker is permanently empty in a way no future event can change — the repo itself is
archived, for example. "It has been quiet for a while" is never one of the two reasons.

## Cookbook

| Task | Command |
|---|---|
| Everything about assessing the tracker | `/issue-triage` Phases 1–5 — not restated here |
| The ward board (build / work / progress) | `/issue-triage`, *The board* |
| The bed/waiting-room tables, read-only | `/ward-status` |
| Sweep and reap stale `.claude/worktrees` checkouts before counting beds | `/ward-cleanup` |
| Watch one PR to green-and-mergeable, flake vs. regression, re-run a job | `/babysit-ci` |
| Host memory (**not necessarily the binding figure**) | `sysctl -n hw.memsize` |
| Container-runtime memory and CPUs | `docker info --format '{{.NCPU}} cpus, {{.MemTotal}} bytes'` |
| Containers per bed, live | `docker ps --format '{{.Label "com.docker.compose.project"}}' \| sort \| uniq -c` |
| Live memory per container | `docker stats --no-stream --format '{{.Name}} {{.MemUsage}}'` |
| Which beds are occupied | Whatever this project's tooling exposes — a `Makefile` target, a script, or `git worktree list` + `docker ps` |
| Leaked networks (closes the ward, Compose-specific) | `docker network ls` — zero-container entries left over from removed stacks |
| Unstick a PR a patient's treatment conflicted with | `/resolve-pr-conflicts <index>` |
| Run the ward round on a timer | `/loop 30m /triage-loop` |
| Get the handover address | `pwd` — a session cannot learn its own id. `get_session` and `set_session_title` both refuse `"self"`, and `$CLAUDE_CODE_SESSION_ID` is the *transcript* id, a different namespace |
| Title a bed — **the nurse does this, not the bed** | `mcp__ccd_session_mgmt__set_session_title` by id. It refuses `"self"`, so a worker cannot title itself |
| A treating session: hand over on finishing | `mcp__ccd_session_mgmt__list_sessions`, match the nurse's `cwd`, then `mcp__ccd_session_mgmt__send_message` |
| Open a bed unattended (auto) | `Agent` with `isolation: "worktree"`, `run_in_background: true` |
| A background worker: heartbeat | `SendMessage` to `"main"` — `summary` is the five words |
| Open a bed's obs row, then keep it | `TaskCreate`, then `TaskGet` + `TaskUpdate` per heartbeat |
| Read the whole ward's obs at once | `TaskList` |
| Find a bed's session by title, branch or PR | `mcp__ccd_session_mgmt__list_sessions` |
| Discharge a session that said it is ready | `mcp__ccd_session_mgmt__archive_session` — after the user agrees. `"self"` from the treating session |
| Make a `needs-scoping` backlog fit for admission | `/ask-me-questions needs-scoping` |

## Output

**The ward board first** (`/issue-triage`, *The board*), then the bed count from Phase 2 — the
arithmetic, not the answer. Then:

1. **Admitted** — one line each: title, the presenting complaints as links, the primary
   complaint, the branch name, and the territory the patient owns. Say which mode admitted them,
   because "offered" and "already running unattended" are not the same news.
2. **Waiting room** — patients who lost the cross-contamination test, whose territory they
   collided with, and that they are next in line rather than turned away. This is the section
   that makes a quiet ward legible instead of looking like an omission.
3. **Empty beds** — beds the ward could hold that no isolated patient could fill, or patients the
   ward had no bed for. Say which, and what would change it (reaping bed-blockers, closing
   something, widening a grouping).
4. **The ward** — what is running, what is reapable, which sessions have declared themselves
   ready to archive, and whether a leaked-network ceiling is in play.
5. **Not fit for admission** — `blocked`, `needs-scoping` or claimed elsewhere, with the counts.
6. **Next round** — what has to change before another round would admit anybody new.

Every index, PR, branch, run and path is a link (`/issue-triage`, *Link everything you name*).

No narration of the phases, and no restating the tracker changes Phase 1 already reported. The
admissions are the artefact — the cards in attended mode, the obs chart in auto.
