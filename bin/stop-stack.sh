#!/usr/bin/env bash
# SessionEnd hook. Stops the docker compose containers that belong to this session's worktree.
#
# It stops and never removes. The worktree, the volumes, and the images stay. The next session
# in the same worktree starts the stack again and finds its data as it left it.
#
# It finds containers by the label that docker compose puts on each one:
# com.docker.compose.project.working_dir. A container counts when that directory is the
# worktree or sits below it. No project name, compose file name, or port is hard-coded.
#
# It acts only for a session whose cwd is inside <main checkout>/.claude/worktrees/<name>.
# The main checkout's own stack is left running. A project with no docker, or with no stack in
# the worktree, gets no action and no output.
#
# Ported from the Someones.Computer session scripts.
#
# stdin:  the hook JSON: {"session_id": "...", "cwd": "...", "reason": "clear"|"logout"|...}
# stdout: nothing.
# stderr: one line per stopped stack.
#
# Never fatal. Every path exits 0.
set -uo pipefail

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=""
REASON=""
if command -v jq >/dev/null 2>&1; then
    HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
    REASON=$(printf '%s' "$INPUT" | jq -r '.reason // empty' 2>/dev/null || true)
fi

# /clear ends the session, but the same person keeps working in the same worktree.
[ "$REASON" = clear ] && exit 0

command -v docker >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0

CWD=${HOOK_CWD:-$PWD}
common=$(git -C "$CWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
ROOT=$(dirname "$common")
[ -d "$ROOT" ] || exit 0

# Only worktree stacks. The cwd can sit anywhere inside the worktree, so take the first
# segment below .claude/worktrees/.
WORKTREES="$ROOT/.claude/worktrees"
case $CWD/ in
    "$WORKTREES"/*) ;;
    *) exit 0 ;;
esac
REL=${CWD#"$WORKTREES"/}
WT="$WORKTREES/${REL%%/*}"
[ -d "$WT" ] || exit 0

docker info >/dev/null 2>&1 || exit 0

ids=()
while read -r id dir; do
    [ -n "$id" ] || continue
    case $dir/ in
        "$WT"/*) ids+=("$id") ;;
    esac
done < <(docker ps --format '{{.ID}} {{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null || true)

[ "${#ids[@]}" -gt 0 ] || exit 0

echo "stop-stack: session ended. Stopping ${#ids[@]} container(s) of $WT. Volumes and worktree stay." >&2
docker stop "${ids[@]}" >/dev/null 2>&1 || true
exit 0
