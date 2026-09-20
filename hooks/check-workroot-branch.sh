#!/usr/bin/env bash
# SessionStart check: is the main checkout (the "workroot" that every `git worktree add`
# branches off of) sitting on something other than its default branch?
#
# Agents are meant to do task work in a worktree, never in the main checkout itself. The main
# checkout isn't just another branch to leave mid-task -- every other worktree's `main` /
# `origin/main` reference resolves through it, and `git worktree add <path> main` reads
# whatever the main checkout currently has checked out for its local `main` ref. When
# something (an agent working directly in the root instead of adding a worktree, an IDE
# integration, a stray `git checkout <branch>` run from the wrong directory) leaves the main
# checkout on a feature branch, nothing looks wrong until the next session starts *in the main
# checkout* and inherits that branch instead of main, or a new worktree forks from the wrong
# point without anyone noticing.
#
# Detection: a linked worktree's `.git` is a *file* pointing at
# `<main-checkout>/.git/worktrees/<name>`. The main checkout's `.git` is a real directory. That
# is cheaper and more reliable than parsing `git worktree list` output, and it's the same
# distinction `git` itself uses.
#
# This only fires when the repo actually uses the worktree-per-task pattern -- a lone checkout
# with no linked worktrees is never nagged for being mid-feature-work on its own branch, since
# for that project there is no "workroot" role for it to be pulled out of.
#
# Canonical copy: agent-standards/hooks/check-workroot-branch.sh. Unlike check-wiring.sh, this
# one does not need to survive an uninitialised submodule, so symlink it (see
# `README.md`'s "Session-start workroot-branch check").
#
# Register in .claude/settings.json:
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/check-workroot-branch.sh","timeout":10}]}]}}
#
# stdout from a SessionStart hook is injected into the session as context, so anything printed
# here is what Claude sees. Silent on success. Never switches branches for you -- unlike
# check-wiring.sh's submodule init, moving HEAD in the main checkout is not obviously safe
# (there may be a reason it's parked there), so this only warns. Always exits 0 -- a workroot
# check must never be the reason a session fails to start.
set -uo pipefail

root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$root" 2>/dev/null || exit 0

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

# Only the main checkout is in scope -- a linked worktree's .git is a file, not a directory.
[ -d .git ] || exit 0

# Only fire once the worktree-per-task pattern is actually in use here.
other_worktrees="$(git worktree list --porcelain 2>/dev/null | grep -c '^worktree ')"
[ "${other_worktrees:-0}" -gt 1 ] || exit 0

current_branch="$(git branch --show-current 2>/dev/null)"
[ -z "$current_branch" ] && exit 0    # detached HEAD -- a different problem, not this check's

default_branch="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
if [ -z "$default_branch" ]; then
    if git show-ref --verify --quiet refs/heads/main || git show-ref --verify --quiet refs/remotes/origin/main; then
        default_branch="main"
    elif git show-ref --verify --quiet refs/heads/master || git show-ref --verify --quiet refs/remotes/origin/master; then
        default_branch="master"
    else
        default_branch="main"
    fi
fi

[ "$current_branch" = "$default_branch" ] && exit 0

cat <<EOF
WARNING -- this repo's main checkout (not a worktree) is on branch '$current_branch', not
'$default_branch'.

Task work belongs in a worktree (\`git worktree add\`), leaving the main checkout on
'$default_branch' as the clean base every new worktree branches off of. Fix this before
creating another worktree or starting work here:
  git status                 # anything uncommitted? stash -u or commit it first
  git log $default_branch..$current_branch --oneline   # anything unmerged? don't just discard it
  git checkout $default_branch
EOF
exit 0
