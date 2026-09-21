#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# SessionStart hook — level local main with origin/main before any work starts,
# and keep the main checkout's app/vendor and app/var in place.
#
# The WorktreeCreate hook already does this (scripts/worktree/create.sh), but only
# when a worktree is created. A session opened straight in the main checkout never
# ran it, so local main could sit tens of commits behind origin while branches were
# cut from it — which is exactly how a change gets built on a stale base and then
# reverts landed work on merge.
#
# stdin:  {"session_id": "...", "cwd": "...", "source": "startup"|"resume"|...}
# stdout: nothing. Everything the user sees goes to fd 3 (see common.sh) so this
#         hook never injects into the model's context.
#
# Never fatal: a hook that fails a session start over an unreachable remote is
# worse than a stale ref. Every path exits 0.
set -uo pipefail

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../worktree/common.sh"

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
WT="${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}"

ROOT=$(repo_root "$WT" 2>/dev/null || true)
[ -n "$ROOT" ] && [ -d "$ROOT" ] || exit 0

# repo_root() deliberately sends every caller to the *main* checkout, worktree
# sessions included (see ensure_app_deps below) — which is right for levelling
# main, but leaves this session's own worktree unchecked. WorktreeCreate is
# supposed to leave submodules and vendor/ populated there; when that step
# didn't finish (a network blip, several worktrees racing at once), nothing
# else ever notices. Repair it here so a broken worktree doesn't stay broken
# for every session opened in it after the one that hit the failure.
if [ "$WT" != "$ROOT" ]; then
    WT=$(git -C "$WT" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$WT")
    ensure_submodules "$WT"
    ensure_app_deps "$WT"
fi

# Nothing to level against, and nothing worth saying about it.
git -C "$ROOT" remote get-url origin >/dev/null 2>&1 || exit 0

# All three are quiet on the common path: `fetch_origin` speaks only when the
# fetch fails, `fast_forward` only when main actually moves or was deliberately
# left alone, and `ensure_app_deps` only when it has to start an install. A
# session start is no place for a line confirming nothing happened.
fetch_origin "$ROOT"
fast_forward "$ROOT" main

# Deliberately after the fast-forward, not before: an install is keyed off
# composer.lock, and levelling main first means it reads the lockfile the session
# is about to work against rather than the one it opened on. It detaches, so it
# costs the hook nothing to run it last.
ensure_app_deps "$ROOT"

exit 0
