#!/usr/bin/env bash
# SessionStart hook. Sweeps worktree stacks that nobody will come back to.
#
# This script carries no docker logic of its own. It hands the sweep to the project's own
# fleet script, then stops. A project with no docker stack has no fleet script. In that case
# this hook does nothing and exits 0.
#
# The fleet script is the first one of these that exists and can run:
#   1. $SESSION_FLEET_SCRIPT
#   2. <main checkout>/scripts/worktree/fleet.sh
# It gets the arguments: reap --quiet --keep <session cwd>
# The --keep argument stops the sweep from reaping the worktree this session starts in.
#
# stdin:  the hook JSON: {"session_id": "...", "cwd": "...", "source": "..."}
# stdout: nothing.
#
# Never fatal. Every path exits 0.
set -uo pipefail

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=""
command -v jq >/dev/null 2>&1 && HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
START="${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}"

FLEET=${SESSION_FLEET_SCRIPT:-}
if [ -z "$FLEET" ]; then
    command -v git >/dev/null 2>&1 || exit 0
    common=$(git -C "$START" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
    FLEET="$(dirname "$common")/scripts/worktree/fleet.sh"
fi
[ -f "$FLEET" ] && [ -x "$FLEET" ] || exit 0

"$FLEET" reap --quiet --keep "${HOOK_CWD:-$PWD}" || true
exit 0
