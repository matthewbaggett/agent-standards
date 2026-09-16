Watch one PR to all-green *and* mergeable, fixing what's in the way as it appears — a fresh
conflict from `main` moving, a red check that's a genuine regression, or a red check that's
infra flake. **Internal helper for `/triage-loop` and `/resolve-pr-conflicts`** — Phase 6's
"unstick the PRs" step and every admitted bed's "watch it to green" step are both this skill,
not bespoke prose repeated per call site. Invoke it directly too, standalone, on any single PR
that needs this loop and isn't part of a ward round.

**This is not `/resolve-pr-conflicts`.** That skill owns the *mechanics* of one merge — reading
the author's intent, resolving on the merits, the marker sweep, the commit shape. This skill
owns the *loop around* a PR once it's pushed: watching CI, telling a flake from a regression,
re-running a job, and noticing when `main` has moved again. Call `/resolve-pr-conflicts` for the
merge itself. This skill is what runs before and after that call.

## Pre-flight checklist

Work through this before the first read of the PR's state. If a box does not hold, stop and
resolve it — this loop exists precisely to stop a red check being waved off before it's read.

- [ ] **This is the loop around a pushed PR, not the merge mechanics** — a fresh conflict is
      handed to `/resolve-pr-conflicts`, not resolved inline here.
- [ ] **The PR index is known**, and its live state (`state,ci,mergeable`) can be read.
- [ ] **No re-run happens before the failing job's actual log has been read** — a red check is a
      claim about the diff until proven otherwise.
- [ ] **Something will be watching before this turn ends** — a `Monitor` armed, or a poll loop
      in the same turn. Never end a turn on "I'll wait and report back" with nothing armed.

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
    F -->|yes| G[Done — hand back or discharge]
    F -->|no, not just draft| H[Report why — review/protection, not yours to fix]
    D -->|something red| I[Read that job's actual log]
    I --> J{Regression, or flake?}
    J -->|flake — infra, network, timeout, unrelated to the diff| K[Re-run just that job]
    K --> A
    J -->|regression — the diff caused it| L[Fix it, push, back to A]
```

**Never skip straight to "re-run it."** A red check is a claim about the diff until proven
otherwise. Re-running without reading the log first is how a genuine regression gets waved off as
a flake. Read the failing step's own log (below), and only reach for a re-run once you can name
*why* this looks infra-caused rather than diff-caused.

## Telling a flake from a regression

| Signal | Reads as |
|---|---|
| The diff touches no file the failing job's error mentions | Flake — nothing in scope could have caused this |
| `net/http`, DNS resolution, a registry pull timing out, "could not resolve host" | Infra/network flake |
| The same job failed on an unrelated PR around the same time, or fails intermittently on `main` | Known-flaky job, not this diff |
| The failure is a specific assertion, a type error, or a test the diff's own files exercise | Regression — fix the diff |
| Every other check on the same commit is green and only one job clusters unrelated failures (e.g. eight E2E specs all fail on the same unrelated redirect) | Usually a shared-fixture/environment problem for that run, not eight coincidental regressions — re-run before assuming eight bugs |

**Read the log before deciding, every time.** `tea api` reaches job logs directly — no browser
session needed for this part:

```bash
tea api "/repos/{owner}/{repo}/pulls/<index>" | jq '.head.sha'
tea api "/repos/{owner}/{repo}/commits/<sha>/statuses" | jq -r 'sort_by(.created_at)|reverse|group_by(.context)|map(.[0])|.[]|"\(.status)\t\(.context)\t\(.target_url)"'
# target_url is a web path like /owner/repo/actions/runs/<index_in_repo>/jobs/<n> — get the real numeric job id first:
tea api "/repos/{owner}/{repo}/actions/runs/<real_run_id>/jobs" | jq '.[] | select(.name=="<job name>") | .id'
tea api "/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"
```

`<real_run_id>` is the run's own `id`, **not** the `index_in_repo` that appears in the web URL —
passing the web-URL number 404s. Find it by matching `commit_sha` and `index_in_repo` in
`GET /repos/{owner}/{repo}/actions/runs?limit=200` if you only have the web path.

## Re-running one job

**Confirmed on this Forgejo: no API or `tea` verb re-runs a job.** `POST
.../actions/runs/{id}/rerun` and `.../rerun-failed-jobs` both 404. `tea actions runs` has no
rerun verb. The only mechanism is the run's own web page — every job in the left-hand list
carries a small circular-arrow icon that re-runs *only that job* (and anything downstream of it,
once it finishes), without re-running what already passed. This needs a page that is actually
authenticated (Claude-in-Chrome, not the in-app Browser pane — the latter has no session on a
private Forgejo and silently 404s instead of showing the run).

1. Navigate to `https://{host}/{owner}/{repo}/actions/runs/{index_in_repo}/jobs/{n}` (the web
   path from the status's `target_url` works directly here, unlike the API).
2. Screenshot, find the failing job's row, click its re-run icon (next to the duration, not
   hover-gated in this Forgejo version).
3. Confirm it actually fired — the job's status flips to "not started"/"waiting for a runner",
   and its URL becomes a fresh `.../jobs/{n}/attempt/{k}`.
4. Go back to watching (below) rather than assuming success.

## Watching without stalling

**Poll in the same turn, or arm a `Monitor` that will re-wake you — never end a turn on "I'll
wait and report back" with nothing armed.** This is `/triage-loop`'s *Bed lifecycle* CI-wait
state in miniature: once you've pushed or re-run and nothing is left for you to speed up, that
is a legitimate stopping point *if* something is watching. A background worker with no `Monitor`
in its tool set hands over cleanly instead ("pushed, CI running, not yet green") and lets
whoever admitted it take the watch — see `/triage-loop`, *Auto — the background workers*.

```bash
# Poll loop, reads the live head sha every iteration — not one captured at the start
while true; do
  sha=$(tea api "/repos/{owner}/{repo}/pulls/<index>" | jq -r '.head.sha')
  cur=$(tea api "/repos/{owner}/{repo}/commits/$sha/statuses" | jq -r 'sort_by(.created_at)|reverse|group_by(.context)|map(.[0])|.[]|"\(.context): \(.status)"')
  echo "$cur"
  echo "$cur" | grep -q ': pending' || break   # every context is terminal
  sleep 30
done
```

## `main` moved again while you were watching

**Not a new problem — the same one, continuing.** A PR that was clean five minutes ago can
conflict now because another PR (in the same ward round, or someone else's) landed on the same
file first. Re-run `git merge-tree` before trusting "I already resolved this" — if it's
conflicted again, go back to the top of the loop (`/resolve-pr-conflicts`), don't report it as
done. `/triage-loop`'s Phase 5 step 3a is this same check, run across every open PR each round.
This skill is what to do once the check finds one.

## Cookbook

| Task | Command |
|---|---|
| Confirm a conflict, no checkout | `git merge-tree --write-tree --name-only origin/<base> origin/<head>` — exit 1 = real conflict |
| Resolve it | `/resolve-pr-conflicts <index>` |
| A PR's live mergeable/CI state | `tea pulls <index> --fields state,ci,mergeable` |
| Every context's latest status, deduped | see the `jq` one-liner above — don't use `tea pulls --fields ci` alone, it can drop a row |
| Find the real run id behind a web-URL index | `tea api "/repos/{owner}/{repo}/actions/runs?limit=200"`, match `index_in_repo` |
| A job's log | `tea api "/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"` |
| Re-run one job | the run's web page, per-job circular-arrow icon — Claude-in-Chrome, not the in-app Browser pane |
| Is `mergeable: false` real, or just draft? | `tea api '/repos/{owner}/{repo}/pulls/<index>' \| jq '{draft, mergeable, conflicted_files}'` |
