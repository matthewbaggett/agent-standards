Watch one PR until it's all green and mergeable. Fix what blocks it as it appears: a fresh
conflict from `main` moving, a red check that's a genuine regression, or a red check that's an
infra flake. This skill is an internal helper for `/triage-loop` and `/resolve-pr-conflicts`.
Phase 6's "unstick the PRs" step uses it. Every admitted bed's "watch it to green" step uses it
too. Neither one repeats bespoke prose for this loop. You can also invoke this skill directly,
on any single PR that needs this loop and isn't part of a ward round.

**In a ward round, one PR is never the whole picture.** A fault that fails unrelated PRs, or
one runner that fails them, is a shared cause. `/triage-loop`'s
[`ROUND.md`](../triage-loop/ROUND.md) bead 6 files one issue for it. Bead 8 cancels a job
stuck for 10 minutes in checkout, and re-runs one job at a time.

**This skill isn't `/resolve-pr-conflicts`.** That skill owns the mechanics of one merge. It
reads the intent behind the PR, resolves the merge on its merits, sweeps for markers, and shapes
the commit. This skill owns the loop around a PR once it's pushed. It watches CI, tells a flake
from a regression, re-runs a job, and notices when `main` has moved again. Call
`/resolve-pr-conflicts` for the merge itself. This skill runs before and after that call.

## Pre-flight checklist

Work through this checklist before you first read the PR's state. If a box doesn't hold, stop
and resolve it. This loop exists to stop a red check from getting waved off before anyone reads
it.

- [ ] **This is the loop around a pushed PR, not the merge mechanics.** Hand a fresh conflict to
      `/resolve-pr-conflicts`. Don't resolve it inline here.
- [ ] **You know the PR index**, and you can read its live state (`state,ci,mergeable`).
- [ ] **You read the failing job's actual log before any re-run.** A red check is only a claim
      about the diff until you prove it.
- [ ] **Something watches before this turn ends**: an armed `Monitor`, or a poll loop in the
      same turn. Never end a turn on "wait and report back" with nothing armed.

## The loop

```mermaid
flowchart TD
    A[Read the PR's live state] --> B{Conflicted?}
    B -->|yes| C[Run /resolve-pr-conflicts]
    C --> A
    B -->|no| D{CI all-terminal?}
    D -->|still running| E[Arm a Monitor, wait]
    E --> A
    D -->|all green| F[Mergeable?]
    F -->|yes| G[Done: hand back or discharge]
    F -->|no, not just draft| H[Report why: review or protection, not yours to fix]
    D -->|something red| I[Read that job's actual log]
    I --> J{Regression, or flake?}
    J -->|flake: infra, network, timeout, unrelated to the diff| K[Re-run just that job]
    K --> A
    J -->|regression: the diff caused it| L[Fix it, push, back to A]
```

**Never skip straight to a re-run.** A red check is only a claim about the diff until you prove
it. Skipping the log first can wave off a genuine regression as a flake. Read the failing step's
own log first (see below). Only reach for a re-run once you can name why this looks infra-caused,
not diff-caused.

## Telling a flake from a regression

| Signal | Reads as |
|---|---|
| The diff touches no file the failing job's error mentions | Flake: nothing in scope could have caused this |
| `net/http`, Domain Name System (DNS) resolution, a registry pull timing out, "couldn't resolve host" | Infra or network flake |
| The same job failed on an unrelated PR around the same time, or fails intermittently on `main` | Known-flaky job, not this diff |
| The failure is a specific assertion, a type error, or a test the diff's own files exercise | Regression: fix the diff |
| Every other check on the same commit is green and only one job clusters unrelated failures (for example, eight E2E specs all fail on the same unrelated redirect) | Usually a shared-fixture or environment problem for that run, not eight coincidental regressions. Re-run before you assume eight bugs |

**Read the log before deciding, every time.** `task -x forge -- ci-log` reads job logs directly. You
don't need a browser session for this part. Scripts cover each read: `task -x forge -- pr-status`
(head sha), `task -x forge -- statuses` (the status list), `task -x forge -- ci-runs` (the run list),
`task -x forge -- ci-jobs` (the jobs of a run), and `task -x forge -- ci-log` (the log of a job). Every line
here is a read. This skill writes nothing to the tracker.

```bash
task -x forge -- pr-status <index>            # column 6 is the head sha
task -x forge -- statuses <sha> --latest      # context, state, target-url; one row for each check
task -x forge -- ci-failed <index>            # one row for each red job: run-id, job-id, name, first error line
task -x forge -- ci-log <job-id> --tail 80    # the log of one row, one log at a time
```

`task -x forge -- ci-failed` also takes a commit sha. The `target-url` of a status holds a run index and
a job index. The API takes the run id and the job id, and the two pairs differ. The script maps
one to the other. It also checks that each run belongs to the head commit. It prints no row for a
run of another commit. A log from another commit that passed isn't proof of a flake.
`task -x forge -- ci-runs` and `task -x forge -- ci-jobs` stay for a look at all the runs and all the jobs.
`task -x forge -- ci-log` makes up to three tries, because a busy server answers a log read with a
504. Read logs one after the other. Five reads at the same time all got a 504.

**Read column 4 before you call a failure an E2E fault.** It holds the first `::error::` line of
the log. A job named `E2E (Playwright)` can fail before a test runs. Its log then says
`E2E_STOPPED: Test or Lint failed on this commit before the suite started. This is not an E2E
failure.` The status reads red, and it looks like an E2E fault. Fix the upstream job first.

## Re-running one job

**No API route or script re-runs a job on this Forgejo.** `POST .../actions/runs/{id}/rerun` and
`.../rerun-failed-jobs` both return a 404 error. The CI scripts (`task -x forge -- ci-runs`,
`task -x forge -- ci-jobs`, `task -x forge -- ci-log`) only read. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-ci-runssh). The
only mechanism is the run's own web page. Every job in the left-hand list carries a small
circular-arrow icon. That icon re-runs only that job, and anything downstream of it once it
finishes, without re-running what already passed. This needs a page that's actually
authenticated: use Claude-in-Chrome, not the in-app Browser pane. The in-app pane has no session
on a private Forgejo. It returns a 404 error instead of showing the run.

1. Navigate to `https://{host}/{owner}/{repo}/actions/runs/{index_in_repo}/jobs/{n}`. The web
   path from the status's `target_url` works directly here, unlike the API.
2. Take a screenshot, find the failing job's row, and select its re-run icon. It sits next to
   the duration, and this Forgejo version doesn't hide it behind a hover.
3. Confirm it actually fired. The job's status flips to "not started" or "waiting for a
   runner." Its web address becomes a fresh `.../jobs/{n}/attempt/{k}`.
4. Go back to watching (see below) instead of assuming success.

## Watching without stalling

**Poll in the same turn, or arm a `Monitor` that will re-wake you.** Never end a turn on "wait
and report back" with nothing armed. This mirrors `/triage-loop`'s *Bed lifecycle* CI-wait state.
Once you've pushed or re-run and nothing remains to speed up, that's a legitimate stopping point
if something is watching. A background worker with no `Monitor` in its tool set hands over
cleanly instead: "pushed, CI running, not yet green." It lets whoever admitted it take the
watch. See `/triage-loop`'s *Auto* section, on the background workers.

**Keep a link to the run in view while you wait.** Give the run's web address when the wait
starts, when a push or a re-run starts a new run, and in each status report. The Version
Control System (VCS) doc gives the command that gets it. See
[VCS.md](../../docs/Topics/VCS.md#link-the-run-while-you-wait).

Use `task -x watch --`. It reads the live head sha on every poll, so a push moves the watch with
it. It also checks the merge state:

```bash
task -x watch -- <index>   # run it in the background or under Monitor
```

| Exit | Meaning |
|---|---|
| 0 | Every check passed, every required check is present, and no conflict |
| 1 | A check failed |
| 2 | The pull request conflicts with its base branch |
| 3 | Someone closed or merged the pull request |
| 4 | The timeout came first |

## `main` moved again while you were watching

**This isn't a new problem. It's the same one, continuing.** A PR that was clean five minutes
ago can conflict now, because another PR (in the same ward round, or someone else's) landed on
the same file first. Re-run `git merge-tree` before you trust that you already resolved this. If
it's conflicted again, go back to the top of the loop (`/resolve-pr-conflicts`). Don't report it
as done. `/triage-loop`'s Phase 5 step 3a runs this same check, across every open PR each round.
This skill is what to do once that check finds one.

## Cookbook

| Task | Command |
|---|---|
| Confirm a conflict, no checkout | `git merge-tree --write-tree --name-only origin/<base> origin/<head>`: exit code 1 means a real conflict |
| Resolve it | `/resolve-pr-conflicts <index>` |
| Wait until a PR's checks and merge state settle | `task -x watch -- <index>` |
| A PR's live mergeable and CI state, once | `task -x forge -- pr-status <index>` |
| Every context's latest status, deduped | `task -x forge -- statuses <sha> --latest` |
| The red jobs of a PR, with run id, job id, and first error line | `task -x forge -- ci-failed <index>` |
| Find the real run id behind a web-address index | `task -x forge -- ci-runs --sha <sha>`, match column 2 |
| The jobs of a run | `task -x forge -- ci-jobs <run-id>` |
| A job's log | `task -x forge -- ci-log <job-id> --tail 80` |
| Re-run one job | the run's web page, per-job circular-arrow icon. Use Claude-in-Chrome, not the in-app Browser pane |
| Check whether `mergeable: false` is real or just a draft | `task -x forge -- pr-status <index>`: column 2 is draft, column 3 mergeable, column 4 conflicted files |

See [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) for the scripts. A step that
writes to a PR (a comment, a retitle, a merge) calls `task -x forge -- pr`, not `fj` or `tea`.
