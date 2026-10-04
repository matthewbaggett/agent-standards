#!/usr/bin/env bash
# SessionStart hook. Returns the main checkout to the default branch when its branch has landed.
#
# A main checkout can stay on a feature branch after the PR merges. Every worktree cut from it
# then starts from the wrong place. hooks/check-workroot-branch.sh only warns. This hook fixes
# the safe cases and says why in the others.
#
# It switches the main checkout to the default branch and fast-forwards it when all hold:
#   1. The branch landed (its work is in origin/<default>) or its upstream is gone from origin.
#   2. The checkout has no local changes. Submodule pointers do not count.
#   3. No other session wrote to this checkout in the last 30 minutes.
#   4. The branch has no commit that origin lacks, unless it already landed.
# It never deletes the branch, so no commit is lost. worktree-fleet.sh reaps landed branches.
#
# Otherwise it leaves the checkout as it is and prints one line that says why.
#
# stdin:  the hook JSON: {"session_id": "...", "cwd": "...", "source": "..."}
# stdout: one line when it switched or when it left a wrong branch alone. A SessionStart hook
#         puts stdout in the session, so the session says so. Silent on every other path.
# env:    SESSION_DEFAULT_BRANCH  the default branch. Default: what origin/HEAD names, else main.
#         HEAL_LIVE_MINUTES       how recent a transcript must be to count as live. Default: 30.
#         CLAUDE_CONFIG_DIR       where the session transcripts live. Default: ~/.claude.
#
# Never fatal. Every path exits 0.
set -uo pipefail

# The installer may link this script into .claude/hooks/. Follow the link to find the helpers.
SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
# shellcheck source=bin/worktree-common.sh
. "$HERE/worktree-common.sh" 2>/dev/null || exit 0

say() { printf 'heal-main: %s\n' "$*"; }

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD="" SESSION=""
if command -v jq >/dev/null 2>&1; then
    HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)
    SESSION=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null || true)
fi
START="${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}"

command -v git >/dev/null 2>&1 || exit 0
ROOT=$(repo_root "$START") || exit 0
# Only a main checkout has a .git directory. A bare repository has none.
[ -d "$ROOT/.git" ] || exit 0
git -C "$ROOT" remote get-url origin >/dev/null 2>&1 || exit 0

BRANCH=$(git -C "$ROOT" branch --show-current 2>/dev/null)
[ -n "$BRANCH" ] || exit 0
DEF=$(default_branch "$ROOT")
[ "$BRANCH" != "$DEF" ] || exit 0

GIT_TERMINAL_PROMPT=0 git -C "$ROOT" fetch --prune origin >/dev/null 2>&1 || exit 0
git -C "$ROOT" rev-parse --verify --quiet "refs/remotes/origin/$DEF" >/dev/null || exit 0
git -C "$ROOT" rev-parse --verify --quiet "refs/heads/$DEF" >/dev/null || exit 0

# A transcript written in the last few minutes means another session works in this checkout.
# Claude Code names the transcript directory after the path, with each non-alphanumeric
# character as a dash.
projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "$ROOT" | sed 's/[^A-Za-z0-9]/-/g')"
if [ -d "$projects" ]; then
    live=$(find "$projects" -maxdepth 1 -name '*.jsonl' ! -name "${SESSION:-.none}.jsonl" \
        -mmin "-${HEAL_LIVE_MINUTES:-30}" 2>/dev/null | head -n1)
    if [ -n "$live" ]; then
        say "the main checkout is on '$BRANCH', not '$DEF'. A live session works in it, so it stays as it is."
        exit 0
    fi
fi

landed=0
landed_base "$ROOT" "$BRANCH" >/dev/null && landed=1
track=$(git -C "$ROOT" for-each-ref --format='%(upstream:track)' "refs/heads/$BRANCH")
gone=0
[ "$track" = "[gone]" ] && gone=1

if [ "$landed" -eq 0 ] && [ "$gone" -eq 0 ]; then
    # The branch is live work, or a branch nobody pushed. Leave it. Say why only when the
    # checkout holds something a person must not lose track of.
    if [ -n "$(git -C "$ROOT" status --porcelain --ignore-submodules=all 2>/dev/null)" ]; then
        say "the main checkout is on '$BRANCH', not '$DEF', and holds local changes. It stays as it is."
    elif ! git -C "$ROOT" rev-parse --verify --quiet "$BRANCH@{upstream}" >/dev/null \
        || [ "$(git -C "$ROOT" rev-list --count "$BRANCH@{upstream}..$BRANCH" 2>/dev/null || echo 1)" -gt 0 ]; then
        say "the main checkout is on '$BRANCH', not '$DEF', and holds commits that origin lacks. It stays as it is."
    fi
    exit 0
fi

if [ -n "$(git -C "$ROOT" status --porcelain --ignore-submodules=all 2>/dev/null)" ]; then
    say "the main checkout is on '$BRANCH', not '$DEF', and holds local changes. It stays as it is. Commit or discard them, then run: git -C $ROOT switch $DEF"
    exit 0
fi

if [ "$landed" -eq 0 ]; then
    # The upstream is gone but the work is not in the default branch: a closed PR, or a
    # branch deleted without a merge. The branch stays, so a switch loses nothing.
    ahead=$(git -C "$ROOT" rev-list --count "origin/$DEF..$BRANCH" 2>/dev/null || echo 0)
    reason="its pull request closed with $ahead commit(s) not in '$DEF'. The branch '$BRANCH' stays"
else
    reason="'$BRANCH' landed"
fi

if ! git -C "$ROOT" switch --quiet "$DEF" 2>/dev/null; then
    say "the main checkout is on '$BRANCH', not '$DEF', and $reason, but '$DEF' is checked out in another worktree. It stays as it is."
    exit 0
fi
git -C "$ROOT" merge --ff-only --quiet "origin/$DEF" >/dev/null 2>&1 \
    || say "switched the main checkout to '$DEF', but it could not fast-forward to origin/$DEF."
say "the main checkout left '$BRANCH' for '$DEF' because $reason."
exit 0
