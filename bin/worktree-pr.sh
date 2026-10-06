#!/usr/bin/env bash
# Creates a worktree of an existing pull request branch, ready for a push.
#
# Why: a scratch worktree can't push a pull request branch until it has the full setup. The
# pre-push step fails in turn when the agent-standards submodule is missing, when the other
# submodules are missing, and when no warm dev container exists. bin/worktree-create.sh cuts a
# new branch from the default branch. This script resumes a branch that origin already holds,
# under its exact name, and it finishes the setup.
#
# What it does, in order:
#   1. Fetches origin. Stops when origin has no such branch.
#   2. Adds the worktree under <main checkout>/.claude/worktrees/pr-<slug>, on the branch as
#      named. A local branch that lags origin fast-forwards first.
#   3. Initialises every submodule with `--reference` to the main checkout's copy, when the main
#      checkout holds one. A reference clone shares objects and needs no full download. Then it
#      initialises any nested submodule.
#   4. Links the files named in $WORKTREE_LINK_FILES from the main checkout.
#   5. Runs the project's setup script, when it has one.
#
# It does not warm a dev container. PHPStan, and any check that needs the app's vendor tree,
# needs one of two things: the primary worktree, or a real `composer install` plus the project's
# warm step in this worktree. A symlinked `vendor` folder is not enough.
#
# Usage:  bin/worktree-pr.sh <branch>
# stdout: the absolute worktree path, and nothing else.
# stderr: progress.
# env:    WORKTREE_SETUP_SCRIPT, WORKTREE_LINK_FILES  as for bin/worktree-create.sh.
#         The variables in bin/worktree-common.sh also apply.
# Exit:   0 when the worktree is ready, 1 when it is not.
set -euo pipefail

SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
# shellcheck source=bin/worktree-common.sh
. "$HERE/worktree-common.sh"

BRANCH=${1:-}
[ -n "$BRANCH" ] || die "usage: worktree-pr.sh <branch>"

command -v git >/dev/null 2>&1 || die "git is not installed"
ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-$PWD}") || die "not inside a git repository"

step() { log "  -> $1"; }

step "fetching from origin"
fetch_origin "$ROOT"
git -C "$ROOT" rev-parse --verify --quiet "refs/remotes/origin/$BRANCH" >/dev/null \
    || die "origin has no branch '$BRANCH'. Push it first, or use worktree-create.sh for a new branch."

DESC=$(slugify "$BRANCH")
[ -n "$DESC" ] || die "branch '$BRANCH' slugifies to nothing"
WT="$ROOT/.claude/worktrees/pr-$DESC"
N=2
while [ -e "$WT" ]; do
    WT="$ROOT/.claude/worktrees/pr-$DESC-$N"
    N=$(( N + 1 ))
done

log ""
log "  worktree  $BRANCH"
log "  path      $WT"
log ""

step "creating worktree"
mkdir -p "$ROOT/.claude/worktrees"
if git -C "$ROOT" rev-parse --verify --quiet "refs/heads/$BRANCH" >/dev/null; then
    fast_forward "$ROOT" "$BRANCH"
    git -C "$ROOT" worktree add "$WT" "$BRANCH" >&2 2>&1 || die "git worktree add failed"
else
    git -C "$ROOT" worktree add -b "$BRANCH" "$WT" "origin/$BRANCH" >&2 2>&1 || die "git worktree add failed"
fi
log "    base $BRANCH ($(git -C "$WT" rev-parse --short HEAD))"

if [ -f "$WT/.gitmodules" ]; then
    step "initialising submodules, with --reference to the main checkout"
    # Each top-level submodule borrows the objects of the main checkout's copy, when it has one.
    # Nested submodules then initialise the plain way.
    while read -r _ subpath; do
        [ -n "$subpath" ] || continue
        if [ -e "$ROOT/$subpath/.git" ]; then
            git -C "$WT" submodule update --init --reference "$ROOT/$subpath" -- "$subpath" >&2 2>&1 \
                || log "    ! submodule $subpath failed. Run it by hand in $WT."
        else
            git -C "$WT" submodule update --init -- "$subpath" >&2 2>&1 \
                || log "    ! submodule $subpath failed. Run it by hand in $WT."
        fi
    done < <(git -C "$WT" config -f .gitmodules --get-regexp '^submodule\..*\.path$')
    git -C "$WT" submodule update --init --recursive --jobs 8 >&2 2>&1 \
        || log "    ! nested submodule init failed. Run it by hand in $WT."
fi

if [ -n "${WORKTREE_LINK_FILES:-}" ]; then
    step "linking local files to the main checkout"
    for f in $WORKTREE_LINK_FILES; do
        mkdir -p "$(dirname "$WT/$f")"
        ln -sf "$ROOT/$f" "$WT/$f"
    done
fi

SETUP=${WORKTREE_SETUP_SCRIPT:-}
[ -n "$SETUP" ] || { [ -x "$ROOT/.claude/worktree-setup.sh" ] && SETUP="$ROOT/.claude/worktree-setup.sh"; } || true
if [ -n "$SETUP" ]; then
    [ -x "$SETUP" ] || die "setup script '$SETUP' cannot run. The worktree stays at $WT"
    step "running the setup script"
    ( cd "$WT" && WORKTREE_PATH=$WT WORKTREE_ROOT=$ROOT WORKTREE_BRANCH=$BRANCH "$SETUP" ) >&2 2>&1 \
        || die "setup script failed. The worktree stays at $WT"
fi

log ""
log "  ready - branch $BRANCH"
log "  PHPStan needs the primary worktree, or a real composer install plus the warm step here."
log ""

printf '%s\n' "$WT"
