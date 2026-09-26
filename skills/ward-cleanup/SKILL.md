---
name: ward-cleanup
description: Sweep leftover .claude/worktrees checkouts and reap what's genuinely safe, merged branches, or worktrees whose only "dirty" state is submodule-pointer drift. Free (don't delete) the branch on anything with real unmerged commits. Never touch a worktree that carries genuine uncommitted content. Called at the top of /triage-loop's bed count, and fine to run standalone.
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(du *), Bash(df *), Read, mcp__ccd_session_mgmt__list_sessions, AskUserQuestion
---

`git worktree add` is cheap. Nothing in this repo's tooling ever calls `git worktree remove` on
its own.

A machine that runs `/triage-loop` for a while accumulates dozens of checkouts from finished,
abandoned, or superseded work. Each checkout is a bed nobody is treating. It sits on disk,
inflated by every submodule this repo carries (`agent`, `scclient`, `tray`, `example-app`,
`sdk-go`, `sdk-js`, `sdk-php`, `sdk-python`, `.claude/agent-standards`).

`/triage-loop`'s own Phase 2 already asks "is this a bed-blocker?" This skill answers that
question, instead of a triage nurse working out the answer by hand each round.

**The one rule matters more than the mechanics: never discard uncommitted content without a
human seeing it first.** `git worktree remove` on a dirty worktree needs `--force`. `--force`
will throw away real work. This skill's whole job is telling *harmless* dirt from *real* dirt
before it reaches for `--force`. Harmless dirt is a submodule pointer that drifted because
nobody re-synced it. Real dirt is someone's unfinished edit. This skill only ever removes the
first kind automatically.

## Pre-flight checklist

Work through this before removing anything. If a box doesn't hold, stop. A sweep that skips one
of these steps risks discarding real work.

- [ ] **Never touch the main checkout, or the worktree this session runs from.**
- [ ] **Compare every remaining worktree's path with the live sessions list.** A path matching a
      live session's `cwd` is in use right now. Leave it alone regardless of its git state.
- [ ] **Never `--force` remove a worktree carrying real (non-submodule) dirty content.** A
      gitlink-only diff (a submodule pointer drift) is the only "dirty" state this skill discards.
- [ ] **Remove worktrees one at a time, not in one batched script.** See *Execute removals one at
      a time*, below.
- [ ] **Read this skill's own limits first.** See *What this isn't*, below.

## What "dirty" usually means here, and why it's mostly noise

A worktree with `git status --porcelain` output isn't necessarily a worktree with real work in
it. Two different things produce that output. Conflating them causes two problems: real work
gets discarded, or a nurse stops trusting the whole sweep and leaves everything in place.

| Dirty because | Looks like | Safe to discard |
|---|---|---|
| A submodule's checked-out commit drifted from what the superproject records | `M agent`, `M scclient`, `M .claude/agent-standards` (a gitlink, no content diff) | **Yes.** The submodule's own commits live in its own repo regardless. This is just the parent's pointer. Removing the worktree costs you nothing that isn't already sitting on some ref somewhere. |
| A tracked file has an uncommitted edit, or someone added an untracked file | `M docs/backups.md`, `M src/Repository/UserRepository.php`, `?? notes.txt` | **No.** This is real content. Flag it. Never `--force` over it. |

Telling them apart is mechanical: a path in `git status --porcelain` that's also a row in `git
submodule status` is a gitlink, not a file. Everything else is real.

## The sweep

```mermaid
flowchart TD
    A["1. Enumerate worktrees\n(git worktree list --porcelain)"] --> B["2. Skip anything with a live session on it"]
    B --> C["3. Gather per worktree:\nstatus, submodule status, merged?, ahead of remote?"]
    C --> D{"4. Classify"}
    D -->|"Merged, clean or submodule-only"| E["Full reap:\nremove worktree + delete branch"]
    D -->|"Not merged, clean or submodule-only"| F["Free the bed:\nremove worktree, keep branch"]
    D -->|"Detached HEAD, clean"| G["Free the bed:\nremove worktree"]
    D -->|"Real (non-submodule)\nfile content"| H["Do not touch: flag it"]
    H --> I["5. Staleness read:\ndiff vs fresh main, search issue\nhistory, note if the patch still applies"]
    E --> J["Output: Reaped / Freed / Flagged"]
    F --> J
    G --> J
    I --> J
```

1. **Enumerate.** `git worktree list --porcelain`, skip the main checkout and the worktree this
   session runs from (never touch your own bed).
2. **Skip anything with a live session on it.** Compare every remaining worktree's path with the
   `cwd` field from `mcp__ccd_session_mgmt__list_sessions`. A path that matches a live session is
   in use right now. Leave it, regardless of what its git state says.
3. **Per worktree, gather:**
   - `git status --porcelain`: dirty or clean, and which paths.
   - `git submodule status` (or just `git config -f .gitmodules --get-regexp path`): which of the
     dirty paths are submodule gitlinks rather than real files.
   - `git merge-base --is-ancestor <branch> origin/main`: merged or not.
   - `git ls-remote --heads origin <branch>` plus `git rev-list origin/<branch>..<branch>`: is
     there a pushed copy, and does the local branch carry commits the remote doesn't.
4. **Classify:**

   | Merged | Dirty content | Action |
   |---|---|---|
   | Yes | Clean, or submodule-only | **Full reap.** `git worktree remove --force`, then `git branch -D`. The branch's content is already in `main`. You lose nothing. |
   | No | Clean, or submodule-only | **Free the bed, keep the branch.** `git worktree remove --force` only. The commits stay on the ref. A future pass (this skill, `/triage-loop` Phase 3's own abandoned-work check, or a human) can still find and finish them. |
   | Detached head (a checkout with no branch pointing at its current commit) | Clean | **Free the bed.** Nothing to preserve, `git worktree remove --force`. |
   | Either | **Real (non-submodule) file content** | **Don't touch.** Run [`/all-good`](../all-good/SKILL.md) in it for the salvage/discard/protect call on each dirty path, then report. See below. |

5. **For every "don't touch" worktree, add a staleness read before reporting it.** This step
   turns "here's a diff" into "here's whether it's worth reviving":
   - Diff each touched file between the branch's `merge-base` with `origin/main` and current
     `origin/main` itself. If the file also changed on `main` since the fork point, say so: the
     old diff may no longer apply cleanly, or a different fix may already supersede it. Don't
     present a week-old patch as if it were still fresh.
   - Run `git log --all --oneline --grep "<issue-number>"` if the branch name or commit subject
     names an issue. Per `VCS.md` (this project's own git rules), *A merged PR does not always
     close the issue it names*. The fix may already be on `main` under a different shape.
     `/triage-loop`'s own Phase 3 already asks for this same check on abandoned work.
   - If the diff patches code or prose that no longer exists in that form (someone rewrote the
     surrounding function, or restructured the doc section), say so plainly. Reviving it would
     mean working out the fix again for current code, not reusing the old patch.

## Execute removals one at a time, not as one bulk script

**A single `git worktree remove` is an ordinary, low-risk action. A chained shell command that
runs dozens of them isn't treated the same way.** This project observed the difference directly.
Identical individual `git worktree remove --force` calls went through without incident. The
permission layer refused the same calls when batched into one script, even just eight of them.
It refused them twice in a row, for two different stated reasons. Both times, it treated the
batch as one big delete it can't undo. Don't fight this by trying to hide the batch. It isn't a
bug to work around. The harness is right to treat "delete dozens of things in one opaque step" as
worth a second look, even when each step alone is fine. Issue removals as separate tool calls.
You can group a few independent ones per call, each on its own line, so every action stays
visible in the transcript. If the permission layer refuses a batch, fall back to one call per
removal, rather than retrying the same shape.

## Output

Three lists, nothing else:

1. **Reaped.** Worktree and branch: both merged, now gone. Just the count and the branch names.
   This list isn't interesting per-item.
2. **Freed.** Worktree removed, branch kept (unmerged but clean/submodule-only). Name each
   branch. A future pass needs to know these still exist and still carry real commits.
3. **Flagged.** Left entirely alone. For each, list which files are genuinely dirty, using
   `/all-good`'s salvage/protect/discard call on them. Note whether the diff is still fresh, or
   whether the target has drifted since. Add one line recommending revive, discard, or
   needs-a-look. This is the list worth a human's actual attention. Keep the other two terse.

## What this isn't

- **Not a merge-conflict resolver.** A worktree that needs `main` merged in to become mergeable
  again is `/resolve-pr-conflicts`'s or `/babysit-ci`'s job, not this skill's. This skill only
  ever removes a checkout, never edits one.
- **Not a decision-maker on flagged content.** This skill's job ends at *reporting* what's dirty
  and whether it looks stale. Reviving something (committing it, opening a PR) or discarding it
  is a call for the human or the calling skill to make, per `VCS.md`'s ordinary destructive-action
  rules.
- **Not a disk-pressure monitor.** `/triage-loop` Phase 2 already measures disk. This skill is
  what you run once that measurement shows a backlog of stale checkouts worth clearing.

## Cookbook

| Task | Command |
|---|---|
| List every worktree and its branch | `git worktree list --porcelain \| awk '/^worktree /{wt=$2} /^branch /{print wt"\t"$2}'` |
| Check whether a path is a submodule gitlink | `git config -f .gitmodules --get-regexp path` |
| Check whether a branch has merged into main | `git merge-base --is-ancestor <branch> origin/main` (exit 0 means yes) |
| Check whether the branch exists on origin, and whether it's ahead | `git ls-remote --heads origin <branch>`, then `git rev-list origin/<branch>..<branch> \| wc -l` |
| Full reap (merged, safe) | `git worktree remove --force <path> && git branch -D <branch>` |
| Free the bed, keep the branch (unmerged, safe) | `git worktree remove --force <path>` |
| Check whether a worktree's target file is stale compared with a fresh `main` | `git diff --name-only <merge-base> origin/main -- <file>` (non-empty means it moved since the fork) |
| Check whether an issue this branch names already landed differently | `git log --all --oneline --grep "<issue-number>"`, then `git merge-base --is-ancestor <sha> origin/main` |
| List which worktrees have a live session on them right now | `mcp__ccd_session_mgmt__list_sessions`, match `cwd` |
