# The ward round, bead by bead

**Read this page at the top of every ward round, and again after every handover.** It's the
rosary of [`/triage-loop`](SKILL.md). Each bead is one check, and the action that the check
leads to. Walk the beads in order. Don't skip a bead because an earlier bead found nothing.

**A round ends only when every bead reports that it has nothing to do.** "No bed free" and
"nobody admissible" end the admission bead. They never end the round. Most of the work on a quiet ward
sits in beads 5 to 11, and none of those beads needs a free bed.

## What a bead reports

Each bead reports one of three results. Write the result in the round's report.

| Result | Means | Effect on the round |
|---|---|---|
| **Acted** | The bead found work, and started it | Walk the beads again from bead 1, in the same turn |
| **Waiting** | Work exists, but it waits on a named event that this round can't speed up (a CI run, a runner fix, a human) | Go to the next bead. Name the event in the report |
| **Nothing** | The check found no work | Go to the next bead |

The round ends when a full walk gives no **Acted** result. Then pick the next interval (bead 12). An
item that a bead acted on earlier in this round reports **Waiting** on the next walk. A card
you spawned, or a status request you sent, doesn't count twice.

## The beads

0. **Re-read this page.** The page is the plan of record for the round. Memory of it isn't.
1. **Signals.** Read every handover, final result, and "background task has ended" notice since
   the last round. A finish signal frees a bed. See [Phase 5](SKILL.md#phase-5-the-ward-round).
2. **Board and recount.** Run `/ward-status`. Note what landed, what's open, and each card or
   obs-chart row. Re-title the beds whose PR opened.
3. **Discharge.** Reap each idle stack that `/ward-cleanup` marks safe. Offer to archive each
   session that said it's ready to archive.
4. **Admission.** Count the beds (Phase 2). Admit each isolated patient that fits (Phases 3
   and 4). If no bed is free, or nobody is admissible, this bead reports **Waiting** or
   **Nothing**, and the walk goes on to bead 5.
5. **CI fails on `main`.** Read one failing job log on `main`. Name the cause: a code regression, a
   flaky job, or a runner fault. For a runner fault, find the runner (see [Find the
   runner](#find-the-runner)). A regression gets one fix PR on `main`, admitted like a patient.
   It outranks every other patient.
6. **A shared cause.** The same job fails on unrelated PRs, or the same runner fails jobs on
   unrelated PRs. Stop every re-run on those PRs. File one issue, or update the open one, with
   the run links and the runner name. Hold the re-runs until that issue clears. The PRs report
   **Waiting**, on that issue.
7. **A sick PR with no live claim.** The PR has a conflict, or its own diff turns CI red. Check
   for a live claim first: the label, the claim line, and `git worktree list`. If a standing
   PR-queue bed exists (a `/pr-patrol` loop, for example), hand the PR to that bed. If not,
   admit the PR as a patient: a `/resolve-pr-conflicts` card or worker for a conflict, and a
   `/babysit-ci` card or worker for a red diff. A sick PR takes the next free bed before any new
   issue does.
8. **Red only from infra, and the fault is clear.** The failure was a full disk, a fetch that
   stopped responding, or a runner crash, and bead 6 no longer holds it. Re-run one job, with `/babysit-ci`'s
   re-run steps. Wait for that job to start on a healthy runner before you re-run the next one.
9. **An idle bed.** A bed has a red PR or an open question, and it sent no heartbeat or handover
   for 60 minutes. Send it a status request: `send_message` for a card, `SendMessage` for a
   background worker. Ask for its state, its PR, and what blocks it.
10. **An orphan claim.** A claim names a session that closed, or a bed with no live session.
    Run the liveness check in `VCS.md`, *Whether the claiming session is still alive*. If the
    session is dead, release the label and delete the claim line. Say so on the issue.
11. **Green and mergeable, waiting on a human.** List each PR with green CI, no conflict, and no
    open question in the round's report. List it once per round. This bead never reports
    **Acted**. It reports **Waiting**, on the human.
12. **The timer.** Pick the next interval from the round's results (see [The
    timer](#the-timer)). Then print the report ([Output](SKILL.md#output)).

## The flow

![The ward round, bead by bead](images/round-beads.svg)

```mermaid
flowchart TD
    R0[Bead 0: re-read ROUND.md] --> B1[1 Signals]
    B1 --> B2[2 Board and recount]
    B2 --> B3[3 Discharge]
    B3 --> B4{4 Bed free and patient admissible?}
    B4 -->|yes| A4[Admit] --> B5
    B4 -->|no| B5{5 main red?}
    B5 -->|yes| A5[Read one log, name the cause and the runner] --> B6
    B5 -->|no| B6{6 Same fault on unrelated PRs?}
    B6 -->|yes| A6[Hold re-runs, file or update one issue] --> B7
    B6 -->|no| B7{7 Sick PR, no live claim?}
    B7 -->|yes| A7[Hand to PR-queue bed, or admit it] --> B8
    B7 -->|no| B8{8 Infra red, fault clear?}
    B8 -->|yes| A8[Re-run one job] --> B9
    B8 -->|no| B9{9 Bed idle 60 min with red PR or question?}
    B9 -->|yes| A9[Send a status request] --> B10
    B9 -->|no| B10{10 Claim from a closed session?}
    B10 -->|yes| A10[Liveness check, release] --> B11
    B10 -->|no| B11[11 List green PRs waiting on a human]
    B11 --> Q{Any bead Acted?}
    Q -->|yes| B1
    Q -->|no| B12[12 Pick the interval, print the report]
    B12 -.->|next tick or handover| R0
```

### Each bead in detail

The next diagram opens each bead into its own questions and outcomes. A green box acts. A
yellow box waits on a named event. A red box finds nothing. Each "no" on a bead's first
question walks on to the next bead.

![The ward round, each bead in detail](images/round-beads-detail.svg)

Both diagrams render from Graphviz sources in `images/src/`. Edit the `.dot` file, and never the
`.svg` file.

## Find the runner

A runner fault looks like a code fault until you read the log. Look for these signs: `No space
left on device`, a checkout that stops responding in `git fetch`, or a job that stops with no
test output.

1. Read the first line of the failing job's log. It gives the runner's `uuid` and its version:

   ```bash
   tea api "/repos/{owner}/{repo}/actions/jobs/<job-id>/logs" | head -1
   # Runner 2cb9…7283 (version:v12.13.2) received task 90944 of job markdownlint, …
   ```

2. Match that `uuid` to a runner name. The runners API gives the name, `uuid`, version, and
   labels. It
   needs an admin token. The repo and org forms return an empty list for instance-wide runners:

   ```bash
   tea api /admin/actions/runners | jq -r '.[] | "\(.name)\t\(.uuid)\t\(.version)\t\(.status)"'
   ```

3. Compare with the other red PRs. The same runner name on unrelated PRs is bead 6. Put the
   runner name, its `uuid`, and the run links in the issue.

## The timer

**Back off only when every bead reports Nothing, or Waiting on a human.** A round that finds a
red or conflicted PR it can act on isn't a no-op. It stays at the base interval, even with no
admission and no discharge.

| The round's results | The next interval |
|---|---|
| Any bead reported **Acted** | Reset to the base interval |
| A bead reports **Waiting** on a machine event (a CI run, a runner fix) | Keep the base interval |
| Every bead reports **Nothing**, or **Waiting** on a human (bead 11) | Back off one step, up to the ceiling |

The steps, the ceiling, and the rule that the loop never stops are in
[the skill file](SKILL.md#the-timer-never-stops-itself-it-backs-off-instead).
