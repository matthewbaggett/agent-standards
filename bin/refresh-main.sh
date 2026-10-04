#!/usr/bin/env bash
# SessionStart hook. Brings the local default branch level with origin before work starts.
#
# A session that opens in the main checkout never ran any refresh. Local main could sit many
# commits behind origin, and a branch cut from it then reverts landed work on merge. This hook
# fetches origin and fast-forwards the default branch. It never rewrites history.
#
# Ported from the Someones.Computer session scripts. The docker, composer, and submodule
# repair steps stayed behind. This version works in any git repository.
#
# stdin:  the hook JSON: {"session_id": "...", "cwd": "...", "source": "..."}
# stdout: nothing, so the hook never writes into the model's context.
# stderr: one line when something needs a person to know.
# env:    SESSION_DEFAULT_BRANCH  the branch to level. Default: what origin/HEAD names, else main.
#
# Never fatal. Every path exits 0.
set -uo pipefail

log() { printf '%s\n' "$*" >&2; }

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=""
command -v jq >/dev/null 2>&1 && HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
START="${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}"

command -v git >/dev/null 2>&1 || exit 0
common=$(git -C "$START" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
ROOT=$(dirname "$common")
[ -d "$ROOT" ] || exit 0
git -C "$ROOT" remote get-url origin >/dev/null 2>&1 || exit 0

BRANCH=${SESSION_DEFAULT_BRANCH:-}
if [ -z "$BRANCH" ]; then
    BRANCH=$(git -C "$ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
    BRANCH=${BRANCH#origin/}
fi
BRANCH=${BRANCH:-main}

GIT_TERMINAL_PROMPT=0 git -C "$ROOT" fetch --prune origin >/dev/null 2>&1 \
    || { log "refresh-main: fetch failed. Working from the refs already local."; exit 0; }

remote="origin/$BRANCH"
git -C "$ROOT" rev-parse --verify --quiet "refs/remotes/$remote" >/dev/null || exit 0
git -C "$ROOT" rev-parse --verify --quiet "refs/heads/$BRANCH" >/dev/null || exit 0
[ "$(git -C "$ROOT" rev-parse "$BRANCH")" != "$(git -C "$ROOT" rev-parse "$remote")" ] || exit 0

if ! git -C "$ROOT" merge-base --is-ancestor "$BRANCH" "$remote"; then
    log "refresh-main: $BRANCH has commits that $remote lacks. Left where it is."
    exit 0
fi

# The worktree that has the branch checked out, if any. The main checkout counts.
wt=$(git -C "$ROOT" worktree list --porcelain 2>/dev/null \
    | awk -v b="branch refs/heads/$BRANCH" '/^worktree /{w=substr($0,10)} $0==b{print w; exit}')
if [ -n "$wt" ]; then
    if [ -n "$(git -C "$wt" status --porcelain --ignore-submodules=all 2>/dev/null)" ]; then
        log "refresh-main: $BRANCH is checked out with local changes in $wt. Left where it is."
        exit 0
    fi
    git -C "$wt" merge --ff-only "$remote" >/dev/null 2>&1 \
        || { log "refresh-main: could not fast-forward $BRANCH in $wt."; exit 0; }
else
    git -C "$ROOT" update-ref "refs/heads/$BRANCH" "$remote" \
        || { log "refresh-main: could not fast-forward $BRANCH."; exit 0; }
fi
log "refresh-main: $BRANCH moved to $(git -C "$ROOT" rev-parse --short "$BRANCH"), level with $remote."
exit 0
