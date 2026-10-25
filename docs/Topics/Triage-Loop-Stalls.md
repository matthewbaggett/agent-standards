# Triage-loop stalls: What stopped a round, and the fix

On 2026-10-04, a `/triage-loop 3 auto` run in the `someones.computer` project stalled. Three
background workers finished their code and couldn't commit it. About an hour passed with
three beds idle. The user asked for two things: write down this stopping and blocking
behaviour, and make a solution.

This page records sixteen stalls. Stalls 1 to 10 come from that run. Stalls 11 to 16 come from
a run on 2026-10-19, and have [their own section](#stuck-work-the-round-skipped-stalls-11-to-16).
For each stall it says what the sources prove, what only the run
showed, and what the [`triage-loop` skill](../../skills/triage-loop/SKILL.md) now does about it.

**Two kinds of evidence appear here.** *Source* means a file in this repo shows it. *Observed*
means the run showed it and no file here can prove it. The page marks each claim.

## The chain

Stalls 1 to 5 form one chain. Each link made the next one worse.

```mermaid
flowchart TD
    A[A pin bump merges with no install run] --> B[The stamp lags the pin]
    B --> C[SessionStart warns. The nurse tells the user and admits three workers]
    C --> D[Each worker finishes, then the guard refuses git commit]
    D --> E[The guard reads CLAUDE_PROJECT_DIR, not the worker's tree]
    E --> F[An install in the worker's own tree fixes nothing]
    F --> G[The nurse runs the installer in the failing checkout]
    G --> H[The nurse runs the check again, and asks no one]
    D --> I[Each worker ends its turn as completed]
    I --> J[The nurse polls for a PR that can't exist]
```

## The ten stalls

| # | Stall | Evidence | Fix | Kind of fix |
|---|---|---|---|---|
| 1 | The nurse read a stale-install warning and admitted anyway | Source, and observed | A wiring gate before admission | Skill text |
| 2 | A refused commit left a worker idle, and a finished worker doesn't wake | Source, and observed | Hand-back rules in the notes, and a stuck-worker step | Skill text |
| 3 | The guard checked a different tree than the worker's own | Source, and observed | The guard reads the commit's own tree and names it | **Enforcement** |
| 4 | The nurse asked the user to run the installer | Source, and observed | The nurse runs the installer, checks again, and asks no one | Skill text |
| 5 | The nurse polled a PR instead of reading the worker | Observed | Read `ListAgents`, the worktree, and the hand-back | Skill text |
| 6 | Three parallel admissions raced on `.git/config` | Observed | Admit one at a time, or retry once | Skill text |
| 7 | `tea pulls merge` hid the real refusal | Source, and observed | Read the real reason. A force needs the user's word | Skill text, and `VCS.md` |
| 8 | No task tool, so no obs chart | Source, and observed | Keep the beds in the report | Skill text |
| 9 | The prose baseline overstated a chunk | Observed | Size a chunk with the live linter | Skill text |
| 10 | The Docker daemon was down | Observed | Say so in the arithmetic. Use tests that need no container | Skill text |

## The wiring gate (stalls 1 and 4)

**Admit nobody until the wiring is clean.** A bed that starts work every commit will refuse is
a wasted bed. The warning at session start told the nurse to tell the user. The nurse did, in
its final report, and then went on. A warning that doesn't stop the next action is a note.

The gate runs in bead 4, before each admission. It checks three facts:

| Check | Command, run from the checkout | What a failure means |
|---|---|---|
| The nurse's own checkout | `<script> --ci` | The install is out of date here |
| The main checkout, the first row of `git worktree list` | The same command, run from there | `CLAUDE_PROJECT_DIR` can name it for a worker |
| The pin on `origin/main`, and its stamp | `git ls-tree origin/main .claude/agent-standards`, then `git show origin/main:.claude/agent-standards.stamp` | Every new worktree starts stale |

Find `<script>` the way `wiring_of` in `hooks/vcs-guard.sh` does. The consumer path
`.claude/agent-standards/hooks/check-wiring.sh` comes first. When the checkout has no
`.claude/agent-standards` folder and has `bin/install.sh`, use `hooks/check-wiring.sh`. Skip the
check only when neither script exists. Observed 2026-10-04: in this repository, the nurse ran
the consumer path, got a missing-file error, and reported the gate as skipped. The guard checked
the tree the whole time.

`--ci` is the same check the guard runs, so a pass here means the guard passes. The plain
`check-wiring.sh` call always exits 0, so it can't gate anything.

When a check fails because the install is stale, the nurse runs the installer in the failing
checkout and runs the check again. It asks the user nothing. See the next section. A check
that still fails after the installer is the only case that reports **Waiting** on the user.

The third check matters most. The installer writes the stamp in the working copy. That clears
the guard on that checkout. The committed stamp on `main` stays stale, so each new worktree
starts stale, and CI fails the PR on the same check. A fix that lives only in a working copy
hides the fault. The durable fix is one commit on `main` that carries the stamp. A project gets
that commit from `templates/workflows/restamp-agent-standards.yml`. See
[Session-Scripts.md](Session-Scripts.md#a-pin-bump-with-a-stale-stamp).

## The nurse runs the installer (stall 4)

On 2026-10-04 the rules told the nurse not to run the installer. The user ran it by hand. On
2026-10-19 an auto mode session stopped to ask about the installer. The user answered that the
installer is an automatic yes. The fix was one command, and the question only stalled the loop.

| Fact | Evidence |
|---|---|
| A stale install is one command to fix: `bin/install.sh` in the failing checkout | Source: `bin/install.sh` |
| The installer is safe to run again. It keeps each settings key the project owns | Source: `bin/install.test.sh` |
| The installer edits `.claude/settings.json` and links hooks, which the auto mode classifier guards | Source: `bin/install.sh` |
| The classifier refused the nurse's `install.sh` run once, with the reason "Self-Modification" | Observed |
| A session must not ask a peer to do what its own permissions block | Source: the `SendMessage` tool description calls it permission laundering |
| A session-start warning that ordered the installer run made an unrelated auto mode session try it. The classifier denied it as `Unauthorized Persistence`. The user had asked only to read a file | Observed 2026-10-19, in a scratch repo with the merged text of PR 314 |
| The same installer, run by a `SessionStart` hook, ran in full. A hook isn't a tool call, so the classifier doesn't judge it | Observed 2026-10-19, same scratch repo |
| A session that the user told to run the installer ran it, with no denial | Observed 2026-10-19, same scratch repo |

The classifier takes authority from the words of the user. Hook text and rule text give none.
So the session-start warning is a status report. It orders no change to `.claude/`. The run
sits in the wiring gate, which the user started with `/triage-loop`. No test has run the gate itself
under auto mode, so the hand-back below stays. A later change can let the
`SessionStart` hook run the installer, which the second row shows to work.

So the rule is this. The nurse runs the installer in the failing checkout, runs `--ci` again,
and says in one line what changed. It asks no question, in auto mode or once mode. It never
commits on `main`. A `chore/` branch carries the change to a PR in PR mode. In ask mode the
change waits for a commit permission. If the check still fails, or the classifier refuses the
installer, the nurse hands back with the exact message. It doesn't ask a worker to run the
installer. The user can add an `autoMode.allow` entry to `~/.claude/settings.json` that permits
the installer in the project's checkouts. That entry loosens a security guard. It's the user's
choice, and the [Auto-Mode.md](Auto-Mode.md) template leaves it out on purpose.

## The guard checks the wrong tree (stall 3)

What the source shows:

- `hooks/vcs-guard.sh` set `PROJECT=${CLAUDE_PROJECT_DIR:-$CWD}`, then ran
  `$PROJECT/.claude/agent-standards/hooks/check-wiring.sh --ci`.
- `check-wiring.sh` moves to `${CLAUDE_PROJECT_DIR:-<git toplevel>}`. It then calls
  `bin/install.sh --check` on that directory.
- The installer compares `.claude/agent-standards.stamp` in that directory with the commit of
  the submodule in that directory.

So the tree the guard read was the value of `CLAUDE_PROJECT_DIR`, or the hook's `cwd` when the
variable was unset. Claude Code sets that variable for hook processes only. It isn't in the
Bash tool's environment, so no probe from a session can read it.

What the run showed: for a worker in an isolated worktree, the variable named a checkout that
wasn't the worker's. First it named the nurse's worktree. Later it named the main checkout.
The installer, run in the worker's own tree, changed nothing the guard read. The stamp had to
be fresh in both the nurse's checkout and the main checkout.

**The change.** The guard now checks the tree the command commits in: the `git -C` target, or
the hook's `cwd`. CI checks that tree when the commit becomes a PR, so the guard now predicts
CI. `CLAUDE_PROJECT_DIR` stays as the fallback, for a tree with no `check-wiring.sh`. The
refusal names the directory it checked, and why it chose it. `hooks/vcs-guard.test.sh` has a
row for each case.

**A linked worktree never reads `CLAUDE_PROJECT_DIR`.** In a worktree, that variable names the
main checkout. The guard detects a worktree when `git rev-parse --git-dir` differs from
`--git-common-dir`. It then uses `git rev-parse --show-toplevel` as the project. A worktree
with no `check-wiring.sh` of its own skips the wiring check. It doesn't fall back to the main
checkout. `check-wiring.sh` follows the same rule when it runs inside a worktree.

**The cost, stated plainly.** A stale stamp on `main` now stops every worker tree, not only the
two checkouts a person fixed. That's correct, because the PR would fail CI. It makes the
third gate check in the previous section essential.

## A finished worker doesn't wake, but it can resume (stalls 2 and 5)

Each worker finished its code, and the guard refused its commit. Each worker refused to
bypass the guard, which was right. One worker said it was waiting for a message that the fix
was on `main`. Each worker ended its turn as completed. Nothing wakes a finished background
subagent. Only a `SendMessage` does.

The skill said that a finished worker exits for good. That was wrong. The `SendMessage` tool
description says a send to a finished agent resumes it from its transcript, so it keeps its
context. The skill now says so.

The nurse then waited by polling for the installer worker's PR. A blocked worker has no PR, so
the poll reported nothing. The user had to tell the nurse to check the background worker, not
the PR.

The fix is in two parts:

| Part | What it says |
|---|---|
| The admission notes | A refused hook is a hand-back. Quote the exact message and the directory it names. Stop, and report. Don't wait: a finished subagent won't wake on its own |
| A stuck-worker step in bead 1 | Read the hand-back. Name what the worker waits on. Resolve it, or ask the user. Then resume the worker with `SendMessage` |

To read a worker, use `ListAgents` for its state, `git status` and `git log` in its worktree,
and its last message. Never read a blocked worker's progress from a PR.

## Parallel admissions race (stall 6)

Three `Agent` calls with `isolation: "worktree"` in one block made `scripts/worktree/create.sh`
fail once with `could not lock config file .git/config: File exists`. That script belongs to
the consuming project. Each call runs `git worktree add`, which writes `.git/config`. Two
writers at once collide.

The skill already warned about this for the scratchpad route. It now says it for every route:
admit one worker at a time, or retry the failed admission once.

## A merge the branch protection refused (stall 7)

`tea pulls merge` printed only `failed to merge PR, is it still open?`. `VCS.md` blamed a
closed PR for that message. That's one cause. A failed required check is another.

Read the cause without merging:

```bash
forgejo-pr-status.sh <index>
forgejo-protection.sh main
```

The merge API itself gives the exact reason. In the run it said that not all required status
checks were successful. But that call merges the PR when it can. Make it only when you mean to
merge:

```bash
tea api -X POST '/repos/{owner}/{repo}/pulls/<index>/merge' -d '{"Do":"merge"}'
```

The override is `"force_merge": true` in that body. **It needs the user's explicit word for
that one PR.** One yes covers one PR. It doesn't cover the next one. `VCS.md` and the
[Auto-Mode.md](Auto-Mode.md) template both say merging needs the user.

## Fallbacks (stalls 8, 9, and 10)

| Stall | What happened | What the skill says now |
|---|---|---|
| 8 | The task tools weren't available, so the nurse couldn't keep the obs chart. [TaskList.md](TaskList.md) explains why: a newer model has no task tool by default | Keep one line for each bed in the report. Read `ListAgents` for the state. Use `TodoWrite` if the project turned it on |
| 9 | The prose baseline held 1,359 rows for a directory that an earlier commit had already cleaned. The chunk looked far bigger than it was | Size a prose chunk with the live linter: `bin/lint-prose-quality.php --file` or `--all`. A baseline row can be stale |
| 10 | The Docker daemon was down, so `docker info` failed | Write "not measured" in the Ward row. Cap the beds low. Use tests that start no container. This already worked in the run |

The story-board bead keeps its rule: with no logged-in browser, it reports **Waiting** on a
login.

## Stuck work the round skipped (stalls 11 to 16)

On 2026-10-19, the round in `Grey.ooo/Someones.Computer` skipped stuck work for hours. Draft PR
2338 fixed issue 2337. That issue blocked six red PRs. The PR sat idle for 42 hours. The round
named it "waiting on 2337" in every report for about four hours, and never judged it. Then the
round asked the user a question. The user said that sessions must run by themselves.
The run showed the first five stalls below. A sixth came up while a session fixed them. No source file here proves them.

| # | Stall | What happened | What the skill says now |
|---|---|---|---|
| 11 | A stale claim counted the nurse's own comment as activity | Issue 2337 carried the `⏳in-progress` label from a dead session on another host. The claim was 43 hours old. The transcript was missing, and the pid had gone. The nurse wrote an evidence comment. The 24-hour rule then saw newer activity, and kept the claim | Only a commit, a push, or a comment by the claimant resets the clock. The nurse's own comment, label change, or note never does. See [the version control reference](VCS.md#whether-the-claiming-session-is-still-alive) |
| 12 | The round asked the user about a stale claim | The round ended a bead with a question in an automatic session. Nobody answered. Six red PRs waited | In auto mode and in `once` mode, no bead asks for a stale claim, a held PR, or an idle bed. The round releases a foreign-host claim over 24 hours old with a silent claimant, and admits a worker, in the same round. The Stop hook blocks a bead 7, 7b, or 10 line that waits on the user |
| 13 | An open PR had no CI status, and no bead read it | PR 2335 was ready, not a draft. Its head had no CI status for 43 hours. Every bead reads red or green only | Bead 7b reads every open PR. No CI status 60 minutes after the push goes to a worker or the patrol. The nurse never pushes an empty commit |
| 14 | A draft with no label sat idle and unowned | PR 2336 was a Work In Progress draft with no `parked` or `blocked` label and no claim. It sat idle for 42 hours. No bead reads idle time | Bead 7b reads the hours since the last push. A PR idle over 24 hours with no label and no live claim gets a worker or the patrol in the same round. The bed table has an `Idle >24h` column |
| 15 | A hold outlived its cause, and a blocker wasn't a patient | Three Renovate PRs sat red on heads 12 to 27 commits behind `main`, for 9 to 42 hours. The round held them behind a red `main`. When `main` turned green, it dispatched no merge worker. Also, the rule that a PR which blocks 3 or more issues is a patient counted only PRs with the `parked` label. Draft PR 2338 had no label and blocked six PRs | When `main` turns green, the same round dispatches the patrol for every held PR (bead 5). The patient rule counts every open PR, whatever its draft state or labels (bead 7b) |
| 16 | A linked worktree of the submodule can't commit | A session worked in a linked worktree of the `agent-standards` submodule. The worktrees share the module config, and that config holds `core.worktree`. The command `git rev-parse --show-toplevel` then named the module directory. The commit guard checked the wiring of that directory, found no installer to run, and refused every commit. Observed 2026-10-19 | Commit from a fresh clone, not from a linked worktree of the submodule. Don't edit the shared config. A fix that clears `core.worktree` for linked worktrees is open |

Two of these share one cause. A bead ended in the waiting state, and no one acted on it. Each
fix gives the bead an action, or one named event that it waits on.

## The bead-walk stop hook

The nurse skipped bead 0 of [`ROUND.md`](../../skills/triage-loop/ROUND.md) in most rounds.
A rule in prose relies on memory. The Stop hook
[`hooks/triage-loop-stop.sh`](../../hooks/triage-loop-stop.sh) reminds the nurse when a
turn ends. Issue 224 holds the decision.

The hook acts on one kind of turn: a turn that `/triage-loop` started. It reads the
transcript and finds the user message that began the current turn. That message must hold
the `<command-name>triage-loop</command-name>` tag. Every other turn passes untouched.

| Turn | Verdict |
|---|---|
| Started by another skill, also in a session that ran a triage loop earlier | Pass |
| A plain chat turn, a subagent, or a session that never ran `/triage-loop` | Pass |
| A worker heartbeat or handover. It starts its own turn | Pass |
| The stop that follows a block (`stop_hook_active` is true) | Pass |
| A `/triage-loop` turn that ends in a bed table with no round report section | Pass (heartbeat) |
| A `/triage-loop` turn whose first line starts `Main CI:` and holds a head sha, whose second line starts `Backlog:` and holds some text, and whose last line starts `Beads walked:` and holds a bead number | Pass |
| Any other `/triage-loop` turn | Block once |

The hook has a second check. It blocks a round report that has a bead 7, 7b, or 10 line that
says the round waits on the user, or asked the user. See stall 12. Such a line must name an
action taken, or the one event it waits on. The test rows cover each case.

The hook has a third check, the timer check. A `/triage-loop` turn or a `/pr-patrol` turn
outside `once` mode must hold one timer call: `ScheduleWakeup`, `CronCreate`,
`CronList`, `CronDelete`, or the `loop` skill. A turn with none blocks once. The block reason
says to arm the loop first, before any side task. Issue 349 holds the case. A round ended
with no timer, and three side requests followed. Nothing woke the loop. A `/pr-patrol` turn
gets this check only. The hook can't see a side task itself, so the rule is in
[`ROUND.md`](../../skills/triage-loop/ROUND.md#arm-the-loop-before-a-side-task) and in the
[patrol gate](../../skills/pr-patrol/SKILL.md#gate-start-the-loop-before-you-do-anything-else).

The block reason tells the nurse to re-read `ROUND.md`, walk the beads, and print the line.
The hook fails open on a missing `jq`, an unreadable transcript, or any error.
`bin/install.sh` links the hook and registers it as a `Stop` hook from
`templates/triage-loop.settings.json`. `hooks/check-wiring.sh` reports a missing link or
entry through the installer's drift list. The test is `hooks/triage-loop-stop.test.sh`.

The `Backlog:` line is the result of bead 1c. It gives the open issue count, the count with no
milestone, the `blocked` count, the claimed count, and the time of the last full read. Issue 271
holds the case. A loop ran about twenty rounds and never read the open issue list. A parked PR
blocked seven issues, and each report called it parked. The line makes an unread backlog
visible. The hook can't tell if the counts are true. It checks that the line exists.

What the hook can't see:

- It checks the lines, not the walk. A `Backlog:` line with made-up counts passes. A line that names beads the nurse didn't walk passes.
  A `Main CI:` line with a made-up sha passes too.
- A round report with a bed table and none of the section names (Waiting room, The beads,
  Next round, Waiting on a human) looks like a heartbeat, so it passes.
- It reads the last message in the transcript when the Stop input has no
  `last_assistant_message`. A transcript that lags can show the previous message.

The skill's Output section must tell the nurse to end each round report with the line. That
change waits for the open PR on `SKILL.md`.

## What changes enforcement

| Change | Type |
|---|---|
| `hooks/vcs-guard.sh` checks the commit's own tree, and names the directory in its refusal | Enforcement |
| `hooks/vcs-guard.test.sh` has rows for the new behavior | Test |
| `hooks/triage-loop-stop.sh` holds a `/triage-loop` turn that has no `Beads walked:` line (see below) | Enforcement |
| `hooks/triage-loop-stop.test.sh` has a row for each verdict | Test |
| The wiring gate, the stuck-worker step, the admission-note rules, and the fallbacks | Skill text. The nurse follows it. Nothing enforces it |
| The merge note in `VCS.md` | Docs |

## After this merges

The `.claude/agent-standards` submodule in `someones.computer` needs a pin bump. Renovate
normally opens it. After the bump, someone must run `.claude/agent-standards/bin/install.sh`
and commit the stamp with the bump. That step is the one that was missing on 2026-10-04.
