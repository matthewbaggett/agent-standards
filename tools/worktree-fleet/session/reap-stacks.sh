#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# SessionStart hook — sweep worktree stacks nobody is coming back to.
#
# The SessionEnd hook (scripts/session/stop-stack.sh) stops a stack, which frees
# the RAM and the port but not the disk, and it only runs when a session ends
# tidily. Neither it nor the WorktreeRemove hook can do anything about a session
# that crashed, or about a stack whose worktree was deleted out from under it —
# and those are precisely the ones nobody knows are there.
#
# A sweep on session start can, because it decides on state rather than on
# events: the branch has landed in main, the worktree has not been touched in
# WORKTREE_IDLE_DAYS, and it is clean. See scripts/worktree/fleet.sh for what
# each case does, and `make stacks` for what it would be looking at.
#
# stdin:  {"session_id": "...", "cwd": "...", "source": "startup"|"resume"|...}
# stdout: nothing. Everything the user sees goes to fd 3 (see common.sh) so this
#         hook never injects into the model's context.
#
# Never fatal, and silent unless it actually collected something: a hook that
# fails a session start over a docker daemon that isn't up is worse than a stale
# container. Every path exits 0.
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)

# --keep is what stops the sweep from reaping the worktree this very session is
# starting in — its branch may well have landed already.
"$HERE/../worktree/fleet.sh" reap --quiet --keep "${HOOK_CWD:-$PWD}" || true

exit 0
