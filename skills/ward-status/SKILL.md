Print where a `/triage-loop` ward currently stands — a table of beds and a table of the
waiting room. **Read-only, no side effects**: no admission, no claim, no comment, no tracker
write, no re-verification. This is an internal helper for `/triage-loop` (and for a human
mid-session who wants the picture without paying for a fresh Phase 1–5 pass) — it is not
`/issue-triage`'s board (`/issue-triage`, *The board*), which covers build/work/progress across
the whole tracker. This is narrower and cheaper: just the ward, as it is right now.

**Called from inside `/triage-loop`** at every point that skill's own *The board* rule already
requires a print (end of Phase 1, end of Phase 5, after each discharge or admission) — this
skill is the mechanism, not a separate step. It is also fine to invoke directly, standalone,
whenever a session wants a quick "what's running" without triggering a full ward round.

## What it reads, and what it never re-derives

| Source | What it gives | Never |
|---|---|---|
| `TaskList` (the obs chart) | Every bed's `owner`, `status`, `activeForm` (last heartbeat), `metadata` (pr/closes/branch) | Don't trust a stale `activeForm` as current truth for CI state — cross-check it |
| `tea pulls list --state open --limit 100 --fields index,title,mergeable,head,ci,labels` | Real-time mergeable/CI/label state per PR a bed owns | Don't re-run `git merge-tree` here — that's a verification step, not a status read |
| `git worktree list` | Which beds are actually checked out on this machine right now | Don't assume a task-list row implies a live worktree — a crashed worker can leave one without the other |
| `tea issues list --state open --fields index,title,labels,milestone` | What's rejected (`blocked`, `needs-scoping`) and what's `⏳in-progress` elsewhere | Don't re-verify any issue's premise — that's Phase 2's job, not this skill's |

## Output — two tables, nothing else

**Beds** — one row per bed that is genuinely **Treating** (spending compute, per
`triage-loop`'s *Bed lifecycle*):

```markdown
| Bed | Patient | Branch | State |
|---|---|---|---|
| 6 | #1453+#1455 reserved-slug list | feature/reserved-app-slugs-themed-refusal | Treating |
```

**Waiting room** — everything else that is not empty, in three groups, in this order:

1. **CI-wait** — a bed that pushed and is only polling a check. Say what it's waiting on.
2. **Rejected, needs a decision** — handed back to the author, or blocked on something external.
   Name the reason in one clause, not a re-statement of the whole verification.
3. **Rejected, not fit** — `needs-scoping` or `blocked` from the tracker itself, grouped by
   reason rather than listed one row per issue if there are more than a handful (e.g. "12 issues
   — infra/production-credential work" rather than 12 separate rows). Link a representative
   issue or two per group, not all of them.

```markdown
| Who | Why waiting |
|---|---|
| #1611 → PR #1617 | CI-wait — E2E re-run in progress |
| PR #1522 | Rejected, needs the author — the infra it fixes no longer exists in that shape |
| #1597, #1445, #1378 | Rejected — needs-scoping, real open design questions |
| #1315, #1479, … (12) | Rejected — infra/production-credential work, outside an unattended session's reach |
```

Close with one line: how many beds are free out of the measured cap (Phase 2's figure), and
whether anything in the waiting room is free-of-conflict and would fill a bed the moment one
opens — that is the one piece of judgement this skill adds on top of a raw read.

## What this is not

- **Not a re-triage.** If the tracker has moved since the last Phase 1–5 pass, this skill still
  reports what the *last* pass and the obs chart say — it does not re-verify anything. If nothing
  in the obs chart or tracker has moved, say so. That is itself useful information ("no change
  since the last ward round").
- **Not a conflict scan.** `/triage-loop`'s own Phase 5, step 3a is what re-runs `git merge-tree`
  across every open PR looking for a conflict that wasn't there before. This skill only reports
  what is already known, cheaply — reach for `/babysit-ci`'s conflict-check mechanics or
  `/triage-loop` itself when the question is "is there a *new* conflict," not "what does the
  board currently say."
- **Times nothing, claims nothing.** A status read is not work on an index — VCS.md, *What gets
  timed*.

## Cookbook

| Task | Command |
|---|---|
| Every bed's obs-chart state | `TaskList` |
| Live PR state for a bed's patient | `tea pulls list --state open --limit 100 --fields index,title,mergeable,head,ci,labels` |
| Which worktrees actually exist | `git worktree list` |
| Rejected/blocked/needs-scoping counts | `tea issues list --state open --fields index,title,labels,milestone` |
