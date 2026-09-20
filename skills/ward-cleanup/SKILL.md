---
name: ward-cleanup
description: Sweep leftover .claude/worktrees checkouts and reap what is genuinely safe — merged branches, or worktrees whose only "dirty" state is submodule-pointer drift — while freeing (not deleting) the branch on anything with real unmerged commits, and never touching a worktree that carries genuine uncommitted content. Called at the top of /triage-loop's bed count, and fine to run standalone.
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(du *), Bash(df *), Read, mcp__ccd_session_mgmt__list_sessions, AskUserQuestion
---

`git worktree add` is cheap, and nothing in this repo's tooling ever calls `git worktree remove`
on its own. A machine that runs `/triage-loop` for a while accumulates dozens of checkouts from
finished, abandoned, or superseded work — each one a bed nobody is treating, sitting on disk,
inflated by every submodule (`agent`, `scclient`, `tray`, `example-app`, `sdk-go`, `sdk-js`,
`sdk-php`, `sdk-python`, `.claude/agent-standards`) this repo carries. `/triage-loop`'s own Phase
2 already asks "is this a bed-blocker?" — this skill is the mechanism that answers it, instead of
a triage nurse re-deriving the categorisation by hand each round.

**The one rule that matters more than the mechanics: never discard uncommitted content without
a human seeing it first.** `git worktree remove` on a dirty worktree needs `--force`, and
`--force` will happily throw away real work. This skill's whole job is telling *harmless* dirt
(a submodule pointer that drifted because nobody re-synced it) from *real* dirt (someone's
unfinished edit) before it reaches for `--force` — and it only ever auto-removes the first kind.

## Pre-flight checklist

Work through this before removing anything. If a box does not hold, stop — a sweep that skips
one of these is how real work gets discarded.

- [ ] **Never touch the main checkout, or the worktree this session is itself running from.**
- [ ] **Cross-checked every remaining worktree's path against live sessions** — a path matching
      a live session's `cwd` is being treated right now and is left alone regardless of git state.
- [ ] **Never `--force` remove a worktree carrying real (non-submodule) dirty content** — a
      gitlink-only diff (a submodule pointer drift) is the only "dirty" state this skill discards.
- [ ] **Removals go one at a time, not batched into one script** — see *Execute removals one at
      a time* below.
- [ ] **This skill's own limits are read** — see *What this is not*, below.

## What "dirty" usually means here, and why it's mostly noise

A worktree with `git status --porcelain` output is not necessarily a worktree with real work in
it. Two very different things produce that output, and conflating them is how real work gets
discarded or, just as bad, how a nurse stops trusting the whole sweep and leaves everything in
place:

| Dirty because... | Looks like | Safe to discard? |
|---|---|---|
| A submodule's checked-out commit drifted from what the superproject records | `M agent`, `M scclient`, `M .claude/agent-standards` — a gitlink, no content diff | **Yes.** The submodule's own commits live in its own repo regardless. This is just the parent's pointer, and removing the worktree loses nothing that isn't already sitting on some ref somewhere |
| A tracked file has an uncommitted edit, or an untracked file was added | `M docs/backups.md`, `M src/Repository/UserRepository.php`, `?? notes.txt` | **No.** This is real content. Flag it. Never `--force` over it |

Telling them apart is mechanical: a path in `git status --porcelain` that is also a row in
`git submodule status` is a gitlink, not a file. Everything else is real.

## The sweep

```mermaid
flowchart TD
    A["1. Enumerate worktrees\n(git worktree list --porcelain)"] --> B["2. Skip anything with a live session on it"]
    B --> C["3. Gather per worktree:\nstatus, submodule status, merged?, ahead of remote?"]
    C --> D{"4. Classify"}
    D -->|"Merged, clean or submodule-only"| E["Full reap:\nremove worktree + delete branch"]
    D -->|"Not merged, clean or submodule-only"| F["Free the bed:\nremove worktree, keep branch"]
    D -->|"Detached HEAD, clean"| G["Free the bed:\nremove worktree"]
    D -->|"Real (non-submodule)\nfile content"| H["Do not touch — flag it"]
    H --> I["5. Staleness read:\ndiff vs fresh main, search issue\nhistory, note if the patch still applies"]
    E --> J["Output: Reaped / Freed / Flagged"]
    F --> J
    G --> J
    I --> J
```

1. **Enumerate.** `git worktree list --porcelain`, skip the main checkout and the worktree this
   session is itself running from (never touch your own bed).
2. **Skip anything with a live session on it.** Cross-check every remaining worktree's path
   against `mcp__ccd_session_mgmt__list_sessions`' `cwd` field. A path that matches a live
   session is being treated right now — leave it, regardless of what its git state says.
3. **Per worktree, gather:**
   - `git status --porcelain` — dirty or clean, and which paths
   - `git submodule status` (or just `git config -f .gitmodules --get-regexp path`) — which of
     the dirty paths are submodule gitlinks rather than real files
   - `git merge-base --is-ancestor <branch> origin/main` — merged or not
   - `git ls-remote --heads origin <branch>` plus `git rev-list origin/<branch>..<branch>` — is
     there a pushed copy, and does the local branch carry commits the remote doesn't
4. **Classify:**

   | Merged? | Dirty content | Action |
   |---|---|---|
   | Yes | Clean, or submodule-only | **Full reap** — `git worktree remove --force`, then `git branch -D`. The branch's content is already in `main`. Nothing is lost. |
   | No | Clean, or submodule-only | **Free the bed, keep the branch** — `git worktree remove --force` only. The commits stay on the ref. A future pass (this skill, `/triage-loop` Phase 3's own abandoned-work check, or a human) can still find and finish them. |
   | Detached HEAD | Clean | **Free the bed** — nothing to preserve, `git worktree remove --force`. |
   | Either | **Real (non-submodule) file content** | **Do not touch.** Run [`/all-good`](../all-good/SKILL.md) in it for the salvage/discard/protect call on each dirty path, then report — see below. |

5. **For every "do not touch" worktree, add a staleness read before reporting it** — this is what
   turns "here's a diff" into "here's whether it's worth reviving":
   - Diff each touched file between the branch's `merge-base` with `origin/main` and current
     `origin/main` itself. If the file changed on `main` too since the fork point, the old diff
     may no longer apply cleanly, or may already be superseded by a different fix — say so rather
     than presenting a week-old patch as if it were still fresh.
   - `git log --all --oneline --grep "<issue-number>"` (per VCS.md's *A merged PR does not always
     close the issue it names*) if the branch name or commit subject names an issue — the fix may
     already be on `main` under a different shape, the way `/triage-loop`'s own Phase 3 already
     asks for abandoned work.
   - If the diff patches code or prose that no longer exists in that form (the surrounding
     function was rewritten, the doc section was restructured), say so plainly — reviving it
     would mean re-deriving the fix against current code, not applying the old patch.

## Execute removals one at a time, not as one bulk script

**A single `git worktree remove` is an ordinary, low-risk action. A single shell command that
chains dozens of them is not treated the same way.** This was observed directly: identical
individual `git worktree remove --force` calls went through without incident, while the same
calls batched into one script — even just eight of them — were refused twice in a row by the
permission layer as bulk irreversible destruction, under two different stated reasons. Don't
fight this by trying to disguise the batch. It isn't a bug to route around, it's the harness
correctly treating "quietly delete dozens of things in one opaque step" as worth a second look
even when each individual step is fine. Issue removals as separate tool calls (optionally a
handful of independent ones per call, each on its own line so every action stays individually
visible in the transcript), and if a batch is refused, fall back to one-per-call rather than
retrying the same shape.

## Output

Three lists, nothing else:

1. **Reaped** — worktree + branch, merged and safely gone. Just the count and the branch names.
   This list is not interesting per-item.
2. **Freed** — worktree removed, branch kept (unmerged but clean/submodule-only). Name each
   branch — a future pass needs to know these still exist and still carry real commits.
3. **Flagged** — left entirely alone. For each: which files are genuinely dirty (`/all-good`'s
   salvage/protect/discard call on them), whether the diff is still fresh or the target has
   drifted since, and one line recommending revive / discard / needs-a-look. This is the list
   worth a human's actual attention. Keep the other two terse.

## What this is not

- **Not a merge-conflict resolver.** A worktree that needs `main` merged in to become mergeable
  again is `/resolve-pr-conflicts`'/`/babysit-ci`'s job, not this skill's — this skill only ever
  removes a checkout, never edits one.
- **Not a decision-maker on flagged content.** This skill's job ends at *reporting* what's dirty
  and whether it looks stale — reviving something (committing it, opening a PR) or discarding it
  is a call for the human or the calling skill to make, per VCS.md's ordinary destructive-action
  rules.
- **Not a disk-pressure monitor.** `/triage-loop` Phase 2 already measures disk. This skill is
  what you run once that measurement says there's a backlog of stale checkouts worth clearing.

## Cookbook

| Task | Command |
|---|---|
| List every worktree and its branch | `git worktree list --porcelain \| awk '/^worktree /{wt=$2} /^branch /{print wt"\t"$2}'` |
| Is a path a submodule gitlink? | `git config -f .gitmodules --get-regexp path` |
| Is a branch merged into main? | `git merge-base --is-ancestor <branch> origin/main` — exit 0 = yes |
| Does the branch exist on origin, and is it ahead? | `git ls-remote --heads origin <branch>`, then `git rev-list origin/<branch>..<branch> \| wc -l` |
| Full reap (merged, safe) | `git worktree remove --force <path> && git branch -D <branch>` |
| Free the bed, keep the branch (unmerged, safe) | `git worktree remove --force <path>` |
| Is a worktree's target file stale against a fresh `main`? | `git diff --name-only <merge-base> origin/main -- <file>` — non-empty means it moved since the fork |
| Has an issue this branch names already landed differently? | `git log --all --oneline --grep "<issue-number>"`, then `git merge-base --is-ancestor <sha> origin/main` |
| Which worktrees have a live session on them right now | `mcp__ccd_session_mgmt__list_sessions`, match `cwd` |
