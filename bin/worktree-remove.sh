#!/usr/bin/env bash
# Tears a worktree down: its compose project, its volumes, a stray listener on its port, the
# worktree itself, and its branch when the branch has landed.
#
# A person runs it by hand, and bin/worktree-fleet.sh runs it when it reaps a landed worktree.
# It is not wired to a hook. A project with no docker stack gets the git work only. An unlanded
# branch stays, because unmerged work is not this script's to throw away.
#
# It refuses any path that is not under <main checkout>/.claude/worktrees/. It deletes volumes
# and branches, so a malformed path must never reach the main checkout.
#
# Usage:  bin/worktree-remove.sh <worktree path>
#         echo '{"worktree_path": "..."}' | bin/worktree-remove.sh      (the hook form)
# stdout: nothing.
# stderr: progress.
# env:    The variables in bin/worktree-common.sh apply.
# Exit:   0 when the worktree is gone, 1 when it is not.
set -euo pipefail

# The installer may link this script into .claude/hooks/. Follow the link to find the helpers.
SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
# shellcheck source=bin/worktree-common.sh
. "$HERE/worktree-common.sh"

WT=${1:-}
if [ -z "$WT" ] && [ ! -t 0 ]; then
    command -v jq >/dev/null 2>&1 || die "jq is needed to read the hook JSON"
    WT=$(cat | jq -r '.worktree_path // empty')
fi
[ -n "$WT" ] || die "usage: worktree-remove.sh <worktree path>"
[ -d "$WT" ] || die "'$WT' is not a directory"
command -v git >/dev/null 2>&1 || die "git is not installed"

WT=$(cd -P -- "$WT" && pwd)
ROOT=$(repo_root "$WT") || die "'$WT' is not inside a git repository"
ROOT=$(cd -P -- "$ROOT" && pwd)

case $WT in
    "$ROOT"/.claude/worktrees/*) ;;
    *) die "refusing to remove '$WT'. It is not under $ROOT/.claude/worktrees/" ;;
esac

PORT=$(worktree_recorded_port "$WT")
PROJECT=$(worktree_project "$WT")
BRANCH=$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)

log ""
log "  removing  ${BRANCH:-<detached>}"
log "  path      $WT"
log ""

step() { log "  -> $1"; }

# The docker work runs only when a stack could exist: the worktree has a compose file, or docker
# already holds containers for its project. With neither, there is nothing to tear down.
if docker_up; then
    if has_compose_stack "$WT" || [ -n "$(docker ps -aq --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null || true)" ]; then
        step "tearing down compose project $PROJECT (containers, networks, volumes, built images)"
        nuke_project "$PROJECT" "$WT"
    fi
fi

# A process outside compose can hold the worktree's port. Free it so a re-created worktree can
# bind it again.
if [ -n "$PORT" ] && command -v lsof >/dev/null 2>&1; then
    PIDS=$(lsof -ti tcp:"$PORT" -sTCP:LISTEN 2>/dev/null || true)
    if [ -n "$PIDS" ]; then
        step "stopping leftover listeners on port $PORT ($(printf '%s' "$PIDS" | tr '\n' ' '))"
        printf '%s\n' "$PIDS" | xargs kill 2>/dev/null || true
    fi
fi

# Decide before the worktree goes. The answer needs neither the containers nor the directory.
CONTAINED_IN=$(landed_base "$ROOT" "$BRANCH" || true)

step "removing worktree"
git -C "$ROOT" worktree remove --force "$WT" >&2 2>&1 || die "git worktree remove failed"
git -C "$ROOT" worktree prune >&2 2>&1 || true

if [ -n "$BRANCH" ] && [ "$BRANCH" != HEAD ]; then
    if [ -n "$CONTAINED_IN" ]; then
        git -C "$ROOT" branch -D "$BRANCH" >/dev/null 2>&1 \
            && step "deleted $BRANCH (already in $CONTAINED_IN)"
    else
        log "  -> kept branch $BRANCH. It has commits that are not in $(default_branch "$ROOT")."
        log "     delete it anyway with:  git branch -D $BRANCH"
    fi
fi

log ""
