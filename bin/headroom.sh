#!/usr/bin/env bash
# SessionStart hook. Warns when many worktree stacks are piling up on the Docker VM.
#
# It warns and never refuses. A block on session start would stop the person who needs the
# session to free space. A project with no docker, or with no worktrees, gets no output.
#
# Ported from the Someones.Computer session scripts. The cached `docker system df` disk reading
# stayed behind, because that command took over four minutes on a large fleet. This version
# counts what is cheap to count: the worktrees under .claude/worktrees and the running
# containers.
#
# stdin:  the hook JSON: {"session_id": "...", "cwd": "...", "source": "..."}
# stdout: nothing.
# stderr: the warning, when there is one.
# env:    HEADROOM_MAX_STACKS      worktree count that draws a warning. Default: 8.
#         HEADROOM_MAX_CONTAINERS  running container count that draws a warning. Default: 40.
#
# Never fatal. Every path exits 0.
set -uo pipefail

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=""
command -v jq >/dev/null 2>&1 && HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
START="${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}"

MAX_STACKS=${HEADROOM_MAX_STACKS:-8}
MAX_CONTAINERS=${HEADROOM_MAX_CONTAINERS:-40}
case $MAX_STACKS$MAX_CONTAINERS in *[!0-9]*) exit 0 ;; esac

command -v docker >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0
docker info >/dev/null 2>&1 || exit 0

common=$(git -C "$START" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
ROOT=$(dirname "$common")

stacks=0
for dir in "$ROOT"/.claude/worktrees/*; do
    [ -d "$dir" ] && stacks=$((stacks + 1))
done
running=$(docker ps -q 2>/dev/null | grep -c . || true)
running=${running:-0}

if [ "$stacks" -ge "$MAX_STACKS" ] || [ "$running" -ge "$MAX_CONTAINERS" ]; then
    {
        echo "headroom: not much room left on the Docker VM."
        echo "  $stacks worktrees (warn at $MAX_STACKS), $running containers running (warn at $MAX_CONTAINERS)."
        echo "  Remove worktrees whose branch landed, or run the project's reap command."
    } >&2
fi
exit 0
