#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# SessionEnd hook — stop this worktree's dev stack, and stop there.
#
# The WorktreeRemove hook (scripts/worktree/remove.sh) tears a worktree down
# completely, but it only fires when somebody explicitly removes the worktree.
# A session that simply ends — finished, closed, or crashed — left five
# containers running, four volumes on disk and a port held out of the 7510–7899
# range, for as long as the machine stayed up. That is per session worked, not
# per piece of work in flight.
#
# So: stop, never destroy. A session ending is not the same as the work being
# finished — the next session in this worktree picks it up with `make up` and
# finds its database exactly as it left it. Reclaiming the disk is the reaper's
# job (scripts/worktree/fleet.sh), which decides on "has this branch landed?"
# rather than "did a session end?".
#
# stdin:  {"session_id": "...", "cwd": "...", "reason": "clear"|"logout"|...}
# stdout: nothing. Everything the user sees goes to fd 3 (see common.sh).
#
# Never fatal: every path exits 0.
set -uo pipefail

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../worktree/common.sh"

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
REASON=$(printf '%s' "$INPUT" | jq -r '.reason // empty' 2>/dev/null || true)

# `/clear` ends the session in the transcript's sense only — the same person is
# still sitting in the same worktree, about to keep working in it.
[ "$REASON" = clear ] && exit 0

CWD=${HOOK_CWD:-$PWD}
ROOT=$(repo_root "$CWD" 2>/dev/null || true)
[ -n "$ROOT" ] && [ -d "$ROOT" ] || exit 0

# Only worktree stacks. The main checkout's stack on 7500 is the one somebody
# leaves running on purpose, and it is not what accumulates. The session's cwd
# may be anywhere inside the worktree, so take the first segment below
# .claude/worktrees/ rather than the cwd itself.
WORKTREES="$ROOT/.claude/worktrees"
case $CWD/ in
    "$WORKTREES"/*) ;;
    *) exit 0 ;;
esac
REL=${CWD#"$WORKTREES"/}
WT="$WORKTREES/${REL%%/*}"
[ -d "$WT" ] || exit 0

docker info >/dev/null 2>&1 || exit 0

PROJECT=$(worktree_project "$WT")
RUNNING=$(docker ps -q --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null || true)
[ -n "$RUNNING" ] || exit 0

log ""
log "  session ended — stopping $PROJECT (volumes and worktree kept; resume with make up)"
stop_project "$PROJECT"
log ""

exit 0
