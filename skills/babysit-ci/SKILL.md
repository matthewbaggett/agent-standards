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

**Read the log before deciding, every time.** `tea api` reaches job logs directly. You don't
need a browser session for this part. The status list has a script, `forgejo-statuses.sh`. The
head sha, the run list, and the job log have no script yet, so those reads stay on `tea api`.
Every line here is a read. This skill writes nothing to the tracker.

```bash
tea api "/repos/{owner}/{repo}/pulls/<index>" | jq '.head.sha'    # no script yet
forgejo-statuses.sh <sha> --latest      # context, state, target-url; one row for each check
# target_url is a web path like /owner/repo/actions/runs/<index_in_repo>/jobs/<n> — get the real numeric job id first:
tea api "/repos/{owner}/{repo}/actions/runs/<real_run_id>/jobs" | jq '.[] | select(.name=="<job name>") | .id'
tea api "/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"
```

`<real_run_id>` is the run's own `id`. It isn't the `index_in_repo` you see in the web address.
Passing the web-address number returns a 404 error. To find the real id, match `commit_sha` and
`index_in_repo` in `GET /repos/{owner}/{repo}/actions/runs?limit=200`, if you only have the web
path.

## Re-running one job

**No API or `tea` verb re-runs a job on this Forgejo.** `POST .../actions/runs/{id}/rerun` and
`.../rerun-failed-jobs` both return a 404 error. `tea actions runs` has no rerun verb either. The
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

Use `watch-pr.sh`. It reads the live head sha on every poll, so a push moves the watch with
it. It also checks the merge state:

```bash
watch-pr.sh <index>   # run it in the background or under Monitor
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
| Wait until a PR's checks and merge state settle | `watch-pr.sh <index>` |
| A PR's live mergeable and CI state, once | `fj pr status <index>` (no script yet) |
| Every context's latest status, deduped | `forgejo-statuses.sh <sha> --latest`. Don't use `fj pr status` alone, it might drop a row |
| Find the real run id behind a web-address index | `tea api "/repos/{owner}/{repo}/actions/runs?limit=200"`, match `index_in_repo` (no script yet) |
| A job's log | `tea api "/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"` (no script yet) |
| Re-run one job | the run's web page, per-job circular-arrow icon. Use Claude-in-Chrome, not the in-app Browser pane |
| Check whether `mergeable: false` is real or just a draft | `tea api '/repos/{owner}/{repo}/pulls/<index>' \| jq '{draft, mergeable, conflicted_files}'` (no script yet) |

See [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) for the scripts. A step that
writes to a PR (a comment, a retitle, a merge) calls `forgejo-pr.sh`, not `fj` or `tea`.
