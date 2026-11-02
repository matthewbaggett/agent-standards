Print where a `/triage-loop` ward currently stands. Print a table of beds, a table of the
waiting room, and a merge-order list of every open PR. **Read-only, no side effects**: no admission, no claim, no comment, no tracker
write, no re-verification. This is an internal helper for `/triage-loop`. It also helps a human
mid-session who wants the picture without paying for a fresh Phase 1 to 5 pass. It's not
`/issue-triage`'s board (`/issue-triage`, *The board*), which covers build, work, and progress
across the whole tracker. This is narrower and cheaper: just the ward, as it's right now.

**Called from inside `/triage-loop`** at every point that skill's own *The board* rule already
requires a print. That's end of Phase 1, end of Phase 5, and after each discharge or admission.
This skill is the mechanism, not a separate step. It's bead 2 of the round in
[`ROUND.md`](../triage-loop/ROUND.md). It reports, and the later beads act. It's also fine to
invoke directly, standalone,
whenever a session wants a quick "what's running" without a full ward round.

## What it reads, and what it never re-derives

| Source | What it gives | Never |
|---|---|---|
| `TaskList` (the obs chart) | Every bed's `owner`, `status`, `activeForm` (last heartbeat), `metadata` (pr/closes/branch) | Don't trust a stale `activeForm` as current truth for CI state. Cross-check it. |
| `forgejo-pr-list.sh --ci --limit 100` | Real-time mergeable/CI/label state per PR, for a bed's PR and for every other open PR | Don't re-run `git merge-tree` here. That's a verification step, not a status read. |
| `git worktree list` | Which beds are actually checked out on this machine right now | Don't assume a task-list row implies a live worktree. A crashed worker can leave one without the other. |
| `forgejo-issue-list.sh --state open` | What's rejected (`blocked`, `needs-scoping`) and what's `⏳in-progress` elsewhere | Don't re-verify any issue's premise. That's Phase 2's job, not this skill's. Skip an issue with the `ignore` label, and skip bot-owned tracking issues (`/issue-triage`, *Ignore bot-owned tracking issues*). |

## Output: Three tables, nothing more

**Beds**: one row per bed that's genuinely **Treating** (spending compute, per
`triage-loop`'s *Bed lifecycle*):

```markdown
| Bed | Patient | Branch | State |
|---|---|---|---|
| 6 | #1453+#1455 reserved-slug list | feature/reserved-app-slugs-themed-refusal | Treating |
```

**Waiting room**: everything else that isn't empty, in three groups, in this order:

1. **CI-wait**: a bed that pushed and is only polling a check. Say what it's waiting on.
2. **Rejected, needs a decision**: handed back to the writer, or blocked on something external.
   Name the reason in one clause. Don't restate the whole verification.
3. **Rejected, not fit**: `needs-scoping` or `blocked` from the tracker itself. Group these by
   reason instead of one row per issue when there are more than a handful. For example, write
   "12 issues: infra/production-credential work" instead of 12 separate rows. Link one or two
   representative issues per group, not all.

```markdown
| Who | Why waiting |
|---|---|
| #1611 → PR #1617 | CI-wait: E2E re-run in progress |
| PR #1522 | Rejected, needs the writer: the infra it fixes no longer exists in that shape |
| #1597, #1445, #1378 | Rejected: needs-scoping, real open design questions |
| #1315, #1479, … (12) | Rejected: infra/production-credential work, outside an unattended session's reach |
```

**Open PRs, in merge order**: one row for each open PR that Forgejo reports as mergeable. Take
the rows from `forgejo-pr-list.sh --ci --limit 100`. Include a PR that no bed owns, and a PR
from outside the ward. Leave out a draft, a conflicted PR, and a PR on hold. The waiting room
already names those. Put the PR first, then its issue. Give each row a rank, a CI bar, and a
reason in one clause. Order the rows so that each merge leaves the next PR clean:

1. A PR that fixes a red `main` goes first.
2. A PR with green CI goes before a PR with CI still running. A PR with failing CI goes last.
3. A PR that another open PR builds on goes before that PR.
4. Between PRs that touch the same files, merge the smaller diff first. The later PR then
   rebases on a smaller change.
5. A tie goes to the older PR.

```markdown
| # | PR | Issue | CI | Why this place |
|---|---|---|---|---|
| 1 | #1617 | #1611 Fix the E2E timeout | 🟩🟩🟩 3/3 | Fixes red main |
| 2 | #1590 | #1544 Add the slug list | 🟩🟩🟩 3/3 | Green, small, no overlap |
| 3 | #1601 | #1580 Rework the nav | 🟨🟩🟩 2/3 | CI running. Touches the files of #1590 |
```

Print this table even when no bed is open. Say "No open PR is mergeable" when it's empty.

Close with one line: how many beds are free out of the measured cap, which is Phase 2's figure.
Say too whether anything in the waiting room is free of conflict and would fill a bed the
moment one opens. That's the one piece of judgement this skill adds on top of a raw read.

## What this isn't

- **Not a re-triage.** If the tracker has moved since the last Phase 1 to 5 pass, this skill still
  reports what the *last* pass and the obs chart say. It doesn't re-verify anything. If nothing
  in the obs chart or tracker has moved, say so. That's itself useful information ("no change
  since the last ward round").
- **Not a conflict scan.** `/triage-loop`'s own Phase 5, step 3a re-runs `git merge-tree` across
  every open PR to look for a conflict that wasn't there before. This skill only reports what's
  already known, cheaply. Reach for `/babysit-ci`'s conflict-check mechanics or `/triage-loop`
  itself when the question is "is there a *new* conflict," not "what does the board currently
  say."
- **Times nothing, claims nothing.** A status read isn't work on an index. See the
  version-control docs (`VCS.md`), *What gets timed*.

## Cookbook

| Task | Command |
|---|---|
| Every bed's obs-chart state | `TaskList` |
| Live PR state for a bed's patient | `forgejo-pr-list.sh --ci --limit 100` |
| Which worktrees actually exist | `git worktree list` |
| Rejected/blocked/needs-scoping counts | `forgejo-issue-list.sh --state open` |
