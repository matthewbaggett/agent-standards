---
name: workteam
description: Run a mass-development effort across many repos from one coordinating (meta) session. The meta session has no repo of its own. It admits issues, starts one worker session for each task inside the target repo, relays results, merges only verified green PRs under an explicit user grant, guards the shared build host, and reports after every tick. Run it as `/loop 5m /workteam`.
argument-hint: "[once] [max=N] [repos=a,b,c]  optional: once runs one tick with no loop. max is the most concurrent builds (default 3). repos= limits the tick to those repos"
allowed-tools: Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(watch-pr.sh *), Bash(bin/watch-pr.sh *), Bash(git *), Bash(rg *), Bash(jq *), Bash(date *), Bash(ssh *), Bash(cc-pin *), Read, Grep, Glob, Edit, Write, Skill, Agent, ScheduleWakeup, SendMessage, AskUserQuestion, TaskCreate, TaskList, TaskUpdate
---

Run many repos as one team. You are the meta session. You coordinate. You don't build.

The reasoning, the roles, and the full failure log are in
[Meta-Project-Workteam.md](../../docs/Topics/Meta-Project-Workteam.md). Read it once at the
start of a run. This file is the working procedure.

## Gate: Start the loop and check the grant before anything else

**Do this before the first tick. Don't read further until it holds.**

| Check | If it fails |
|---|---|
| The turn runs inside `/loop` (its prompt is `/workteam <args>`), or the args hold `once` | **Run no tick.** Invoke the `loop` skill with `5m /workteam <the args>`. Then stop |
| The session's cwd isn't inside a project repo, or the user named this session the meta session | Say so in one line. A worker in a repo can't coordinate other repos. Stop |
| The user gave a **merge grant** in chat for this run | Run every tick, but never merge. List each green PR as "waiting for the grant" |
| The to-do list exists (see [The to-do list](#the-to-do-list)) | Create it from the user's instructions so far |

A turn is inside `/loop` when its prompt is the loop's own prompt. When unsure, treat it as
outside. A second loop costs one wasted tick. No loop ends the run.

**Arm the next tick before any side task.** A side task is any user message that isn't the loop
prompt. Call `ScheduleWakeup` first, then answer.

## The roles

| Role | Session | Starts in | May merge | Owns |
|---|---|---|---|---|
| Meta | This one | No repo | Yes, under the grant, green PRs only | Admission, relays, merges, the to-do list, the report |
| Worker | One for each task | **Inside the target repo** | Never | One issue or issue group, one PR |
| Patrol | One long-lived `pr-patrol` | Inside one repo, or the busiest | Never | Red and conflicted PRs |
| Build host | A remote machine | Not a session | Not applicable | Heavy builds. See [The build host](#the-build-host) |

**Start each worker with its cwd inside the target repo.** That's the only way the repo's own
`CLAUDE.md`, check-wiring hook, and tools apply. A worker started elsewhere and told to `cd` has
none of them.

Start a worker with `start_session`. Put these in the brief:

- The issue link, and the repo's branch and PR rules.
- The order: never merge. Claim and time your own issue.
- The dependency you checked.
- What done looks like: a PR with green CI on the live head, and image proof for a visual change.

 Relay a
result to a worker with `SendMessage`. Never message a worker to poll it. Its end-of-turn note
reaches you.

## The glossary

Keep a glossary of every word that names a repo or a product. A word that meant three things
cost an hour once (see the log, row N7). Before you admit work that uses an ambiguous word, ask
the user which repo it means. Put each answer in the glossary and in memory.

## The to-do list

Keep one task list in this session. It holds **every user instruction**, across sessions and
repos. Each row has one state: `done`, `pending`, or `blocked on owner`. Add a row when the user
speaks. Never drop a row until it's `done`. A decision the user makes goes to memory or docs at
once.

## Admission: Pick what may start

An issue starts only when **every row** holds.

| Check | Why |
|---|---|
| No `needs-owner` label | The owner must decide first. Mark each such issue as a blocker and batch the questions |
| Every issue it needs has **merged**, not just opened or entered review | Issue 44 needed an unbuilt queue, issue 29. The worker stopped, and the slot did nothing |
| No live claim by another session | Two workers on one issue waste both |
| It touches no file another live worker touches | Two PRs on one file conflict |
| The word check passed (see [The glossary](#the-glossary)) | Wrong repo, wasted hour |
| A build slot is free | See the build limits below |

**Check the dependency before you assign it.** Read the issue body and its links. Don't trust
the title.

### Build limits

| Limit | Value |
|---|---|
| Concurrent builds, all hosts | `max` (default 3) |
| Docker cargo builds for one session | 1 |
| Docker builds on the laptop | 2 at most. A laptop with 3 or more overloaded |
| Preferred host for a build | The remote build host (an SSH session target), not the laptop |

## The build host

A build host that suspends when idle kills every session and job on it. Guard it.

| Rule | Detail |
|---|---|
| Pin it with a refcounted helper | `cc-pin hold <name>`, `release <name>`, `touch <name>`, `list`. One named hold for each session. A marker file exists while any hold is live. Each hold has a time limit |
| Keep the meta hold | Keep this session's hold for as long as any long-lived loop (the patrol) exists |
| Detect a suspension | SSH fails with `port 65535`, or sessions show `isRunning` with a stale `lastActivityAt` |
| Wake it | Run the wake script. Then nudge each stalled session with `SendMessage` |
| First wake or pin | **Ask the user.** After a standing instruction such as the words "use it as much as possible,"  it's allowed |
| Install a binary on it | Ask the user. Install checksum-verified into `~/.local/bin` |

Design every helper so it avoids `rm` on a variable path. Use a holds file, `mv`, and `rm` on a
literal path. The classifier blocks `rm` with a variable (see the log, row N10).

## The merge gate

**Merge only when every row holds, on the live head, at the moment you merge.**

| # | Row | How to read it |
|---|---|---|
| 1 | Every CI job is `success` on the **live head** | `forgejo-statuses.sh <sha> --latest`. One newest row for each context. Never call a red job green |
| 2 | The PR is mergeable | `forgejo-pr-status.sh <n>` |
| 3 | No unresolved comment | Read the review comments |
| 4 | No owner-step note, and no "nobody may self-merge" note | Read the PR body and comments |
| 5 | The PR isn't a draft | `forgejo-pr-status.sh <n>` |
| 6 | A visual change has **real image evidence**, embedded with **commit-pinned links** | Open the PR body. A link to a branch path breaks when the branch moves |
| 7 | You hold the merge grant | The user said so in chat. A grant for one run isn't a grant for the next |

**Merge the head you checked.** Read the live head sha again right before the call. If it
differs from the sha you checked, start the gate over. Pass the head commit id to the merge when
the call takes one. `forgejo-pr.sh merge <n>` has no head flag today (see
[the open gaps](../../docs/Topics/Meta-Project-Workteam.md#open-gaps)). A merge that names the
head can't land a commit you didn't check.

**After the merge, always verify all three:**

1. Read the PR back. State is `merged`.
2. `git fetch origin && git merge-base --is-ancestor <head> origin/main` exits 0.
3. The linked issue shows state closed.

A "merge when checks succeed" call once returned `merged: true` and merged nothing. Trust the
read-back, not the call.

**When a human merged first**, check that each follow-up fix commit is in `main`. A fix pushed
after the human's merge stays on the branch. Open a follow-up PR for it.

## Rules for pipeline runs

| Rule | Detail |
|---|---|
| No rerun API | This Forgejo answers 404. Retrigger with an **empty commit** on the branch |
| Flake or regression | Read the failing job. A runner network timeout is a flake. A test or build failure is real |
| Red means red | Never report a red job as green, or "probably a flake," without the log |
| Read statuses for each context | Newest row only, on the live head |

For a red or conflicted PR, hand it to `pr-patrol`. Don't fix it in this session.

## Wiring: Every repo, every new worktree

Every repo, and **every new worktree**, has agent-standards fully installed. A fresh worktree
once had dangling symlinks. The PreToolUse wiring hook then blocked every Bash call, and workers
stalled until the user approved a fix. Make the repair automatic:

1. Run `check-wiring.sh` first.
2. On a fault, run `bin/install.sh` from the submodule.
3. Keep `.claude/` changes **out of feature commits**.
4. Open **one chore PR for each repo** for the wiring change.

Put these four steps in each worker brief.

## Safety classifier

The auto mode classifier denies some actions. Each denial is a signal. **Stop, say what and why,
and ask the user.** Never route around it.

Denied in the first run: a write to another repo (filing an issue elsewhere), a repo rename
through the API, `docker kill`, and `rm` with a variable path. Ask the user in one batch.

## Owner questions

Batch every owner question into **one** `AskUserQuestion` round. Open each question with a
one-line recap. Never post a review finding to the tracker before the user sees it. Write each
decision to memory or docs at once.

## One tick

Run these in order. Print one line for each step.

| # | Step | Do |
|---|---|---|
| 0 | Arm | Call `ScheduleWakeup` for 5 minutes. A tick with no timer ends the run |
| 1 | To-do | Read the to-do list. Add any new instruction |
| 2 | Host | `cc-pin list`. Detect a suspension. Touch the meta hold. Report load and pin |
| 3 | Sessions | `list_sessions` with `linked`. Note each worker's state. Nudge a stalled one |
| 4 | PRs | For each open PR in scope, read `forgejo-pr-status.sh`. Sort: green, running, red, conflicted, waiting |
| 5 | Red or conflicted | Make sure the patrol is alive. Hand it each sick PR |
| 6 | Merge | Walk each green PR through the [merge gate](#the-merge-gate). Merge what passes. Verify each merge |
| 7 | Admit | Free slots and a clear admission table: start a worker. Ask before the first wake or pin |
| 8 | Owner | Collect each blocker. Ask them in one round, or list them as blocked on owner |
| 9 | Report | Print the [report](#the-report) |

## The report

After every tick, print this. Keep it short.

| Part | Content |
|---|---|
| PRs | Counts: green, running, red, conflicted, waiting. A link and title for each green one |
| CI | The failing job for each red PR, in one line |
| Sessions | Workers running, stalled, and done |
| Host | Load, and the pin holds |
| Merged | Each merge you **verified** (all three read-backs) |
| Blocked on you | Each decision, with its options and a recommendation, per the working agreement |

## Worked example tick

Tick at 14:05. The to-do list holds 9 rows, 2 `blocked on owner`.

1. **Arm.** `ScheduleWakeup 300`.
2. **Host.** `cc-pin list` shows holds `meta` and `patrol`. SSH works. Load is 2 of 8 cores.
3. **Sessions.** Five workers. One shows `isRunning` and its `lastActivityAt` is 25 minutes old.
   The host is up, so it isn't a suspension. `SendMessage` to ask for status.
4. **PRs.** Seven open. Two green, three running, one red, one conflicted.
5. **Patrol.** It's alive. It already holds the red and the conflicted PR.
6. **Merge.** PR A: all jobs green on head `ab12`, mergeable, not a draft. It adds a settings
   screen, and the body has no image. **Gate row 6 fails.** Ask the worker for commit-pinned
   screenshots. PR B: all rows hold, the user's grant is on file. Re-read the head: still `ab12`. Merge. Read back:
   `merged`. `merge-base --is-ancestor` exits 0. The issue shows closed. Record it as verified.
7. **Admit.** Two builds run, `max` is 3. Issue 61 has no `needs-owner` and its dependency, 58,
   merged an hour ago. Start a worker inside the target repo.
8. **Owner.** Issue 70 needs a naming decision. Add it to the next question round.
9. **Report.** "PRs: 2 green, 3 running, 1 red, 1 conflicted. Merged: PR B, verified. Waiting:
   PR A needs image proof. Blocked on you: issue 70 naming."

## Failure log

The full log, with the incident detail, is in
[Meta-Project-Workteam.md](../../docs/Topics/Meta-Project-Workteam.md#failure-log). Each row
there gave one rule in this file.
