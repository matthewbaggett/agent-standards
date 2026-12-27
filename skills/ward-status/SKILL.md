Print where a `/triage-loop` ward currently stands. Print a table of beds, a table of the
waiting room, and a merge-order list of every open PR. **Read-only, no side effects**: no admission, no claim, no comment, no tracker
write, no re-verification. This is an internal helper for `/triage-loop`. It also helps a human
mid-session who wants the picture without paying for a fresh Phase 1 to 5 pass. It is not
`/issue-triage`'s board (`/issue-triage`, *The board*), which covers build, work, and progress
across the whole tracker. This is narrower and cheaper: just the ward, as it is right now.

**Called from inside `/triage-loop`** at every point that skill's own *The board* rule already
requires a print. That is end of Phase 1, end of Phase 5, and after each discharge or admission.
This skill is the mechanism, not a separate step. It is bead 2 of the round in
[`ROUND.md`](../triage-loop/ROUND.md). It reports, and the later beads act. It is also fine to
invoke directly, standalone,
whenever a session wants a quick "what is running" without a full ward round.

## What it reads, and what it never re-derives

| Source | What it gives | Never |
|---|---|---|
| The beds file, `beds.tsv` (the record) | Every bed's number, issues, PR, last status, and update time, one bed on each line | Do not trust a stale last status as current truth for CI state. Cross-check it. |
| The task list (the obs chart), only with no beds file | What each row shows. Read it with the [read tools](../../docs/Topics/Tool-Names.md#task-list-and-wrap-up) | Do not write to the list. This skill only reads |
| `vcs pr list --ci --limit 100` | Real-time mergeable/CI/label state per PR, for a bed's PR and for every other open PR | Do not re-run `git merge-tree` here. That is a verification step, not a status read. |
| `git worktree list` | Which beds are actually checked out on this machine right now | Do not assume a task-list row implies a live worktree. A crashed worker can leave one without the other. |
| `vcs issue list --state open` | The rejects (`blocked`, `needs-scoping`) and what is `⏳in-progress` elsewhere | Do not re-verify any issue's premise. That is Phase 2's job, not this skill's. Skip an issue with the `ignore` label, and skip bot-owned tracking issues (`/issue-triage`, *Ignore bot-owned tracking issues*). |

## Output: Three tables, nothing more

**Beds**: one row per bed that is genuinely **Treating** (spending compute, per
`triage-loop`'s *Bed lifecycle*):

```markdown
| Bed | Patient | Branch | State |
|---|---|---|---|
| 6 | #1453+#1455 reserved-slug list | feature/reserved-app-slugs-themed-refusal | Treating |
```

**Waiting room**: everything else that is not empty, in three groups, in this order:

1. **CI-wait**: a bed that pushed and is only polling a check. Say what it is waiting on.
2. **Rejected, needs a decision**: handed back to the writer, or blocked on something external.
   Name the reason in one clause. Do not restate the whole verification.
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
the rows from `vcs pr list --ci --limit 100`. Include a PR that no bed owns, and a PR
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

Print this table even when no bed is open. Say "No open PR is mergeable" when it is empty.

Close with one line: how many beds are free out of the measured cap, which is Phase 2's figure.
Say too whether anything in the waiting room is free of conflict and would fill a bed the
moment one opens. That is the one piece of judgement this skill adds on top of a raw read.

## What this is not

- **Not a re-triage.** If the tracker has moved since the last Phase 1 to 5 pass, this skill still
  reports what the *last* pass and the obs chart say. It does not re-verify anything. If nothing
  in the obs chart or tracker has moved, say so. That is itself useful information ("no change
  since the last ward round").
- **Not a conflict scan.** `/triage-loop`'s own Phase 5, step 3a re-runs `git merge-tree` across
  every open PR to look for a conflict that was not there before. This skill only reports what is
  already known, cheaply. Reach for `/babysit-ci`'s conflict-check mechanics or `/triage-loop`
  itself when the question is "is there a *new* conflict," not "what does the board currently
  say."
- **Times nothing, claims nothing.** A status read is not work on an index. See the
  version-control docs (`VCS.md`), *What gets timed*.

## Cookbook

| Task | Command |
|---|---|
| Every bed's state | Read `beds.tsv` in the folder where `/triage-loop` keeps it |
| Live PR state for a bed's patient | `vcs pr list --ci --limit 100` |
| Which worktrees actually exist | `git worktree list` |
| Rejected/blocked/needs-scoping counts | `vcs issue list --state open` |
