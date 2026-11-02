#!/usr/bin/env bash
# Check that the git hooks of this clone are installed and can run.
#
# Answers: will a commit lint and a push test here? A hook that was never installed, or that
# cannot start, lets a lint or test failure reach CI. See docs/Topics/Git-Hooks-hk.md.
#
# Checks, in order:
#   1. A `pre-commit` and a `pre-push` hook exist, and each is executable. The hooks dir is
#      core.hooksPath, or `hooks/` in the common git dir.
#   2. Each hook is an hk shim, or core.hooksPath points at a `git-hooks` dir.
#   3. For an hk shim: the environment does not set HK=0 or HK_SKIP_HOOK, and `mise x -- hk`
#      (or `hk`) starts.
#
# Usage: check-git-hooks.sh [--dir <repo>]
# Exit 0  = the hooks are installed and can run. Prints one `ok` line.
# Exit 1  = a hook is missing or cannot run. Prints one line for each fault, and the fix.
# Exit 64 = usage error.

set -uo pipefail

dir=.
while [ $# -gt 0 ]; do
    case "$1" in
        --dir) dir=${2:-}; shift 2 || exit 64 ;;
        *) echo "usage: check-git-hooks.sh [--dir <repo>]" >&2; exit 64 ;;
    esac
done
cd "$dir" 2>/dev/null || { echo "check-git-hooks: no such directory: $dir" >&2; exit 64; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "check-git-hooks: not a git repo: $dir" >&2; exit 64; }

faults=()
hp=$(git config --get core.hooksPath 2>/dev/null || true)
if [ -n "$hp" ]; then
    case "$hp" in /*) hooks_dir=$hp ;; *) hooks_dir=$(git rev-parse --show-toplevel)/$hp ;; esac
else
    hooks_dir=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)/hooks
fi

uses_hk=0
for h in pre-commit pre-push; do
    f=$hooks_dir/$h
    if [ ! -f "$f" ]; then
        faults+=("no $h hook in $hooks_dir")
    elif [ ! -x "$f" ]; then
        faults+=("the $h hook is not executable: $f")
    elif grep -qs 'hk ' "$f"; then
        uses_hk=1
    else
        case "$hooks_dir" in
            */git-hooks) ;;
            *) faults+=("the $h hook is neither an hk shim nor from git-hooks/: $f") ;;
        esac
    fi
done

if [ "$uses_hk" -eq 1 ]; then
    [ "${HK:-1}" = 0 ] && faults+=("HK=0 is set, so every hook exits at once")
    [ -n "${HK_SKIP_HOOK:-}" ] && faults+=("HK_SKIP_HOOK=${HK_SKIP_HOOK} is set, so those hooks skip")
    if command -v mise >/dev/null 2>&1; then
        mise x -- hk --version >/dev/null 2>&1 || faults+=("'mise x -- hk' does not start. Run: mise install")
    elif ! command -v hk >/dev/null 2>&1; then
        faults+=("neither mise nor hk is on PATH, so the hook cannot start. Install mise, then run: mise install")
    fi
fi

if [ "${#faults[@]}" -eq 0 ]; then
    echo "check-git-hooks: ok ($hooks_dir)"
    exit 0
fi
printf 'check-git-hooks: FAIL: %s\n' "${faults[@]}"
echo "Fix: mise install && mise run hooks   (or: make hooks, or git-hooks/install.sh)"
exit 1
