#!/usr/bin/env bash
# Opt-in installer for the pre-commit (advisory) and pre-push (blocking) hooks. Never run automatically —
# see docs/Topics/VCS.md's "Suggested git hooks (opt-in)" for why installing a git hook is
# never something a session does on its own initiative.
#
# Sets core.hooksPath to this directory, git's own supported way to point at an out-of-tree
# hooks directory. That is a single repo-config write, shared by every worktree the same way
# core.hooksPath always is — install once, from anywhere in the repo, and it applies
# everywhere. It replaces whatever `.git/hooks/` would otherwise be consulted, so this script
# checks for an existing hooksPath or existing hook scripts first and refuses to clobber them
# rather than silently disabling another tool's hooks (hk, husky, pre-commit.com, ...).
#
# Usage:
#   ./git-hooks/install.sh             install
#   ./git-hooks/install.sh --uninstall unset core.hooksPath, back to git's default
set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not inside a git repo" >&2; exit 2; }
cd "$root" || exit 2

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "${1:-}" = --uninstall ]; then
    current=$(git config --get core.hooksPath 2>/dev/null || true)
    if [ "$current" != "$HERE" ]; then
        echo "install.sh: core.hooksPath is '$current', not this directory — nothing to undo"
        exit 0
    fi
    git config --unset core.hooksPath
    echo "install.sh: core.hooksPath unset — back to git's default .git/hooks/"
    exit 0
fi

existing=$(git config --get core.hooksPath 2>/dev/null || true)
if [ -n "$existing" ] && [ "$existing" != "$HERE" ]; then
    cat >&2 <<EOF
install.sh: core.hooksPath is already set to '$existing'.
Not overwriting it — that would silently disable whatever hook manager owns it. Either merge
these scripts into that setup by hand, or unset it first:
  git config --unset core.hooksPath
EOF
    exit 1
fi

for h in pre-commit pre-push; do
    default="$root/.git/hooks/$h"
    if [ -f "$default" ] && [ ! -L "$default" ]; then
        cat >&2 <<EOF
install.sh: $default already exists and isn't a symlink this installer made.
Not overwriting a hook you (or another tool) put there by hand. Merge it with
git-hooks/$h yourself, or move it aside first.
EOF
        exit 1
    fi
done

git config core.hooksPath "$HERE"
echo "install.sh: core.hooksPath set to $HERE"
echo "  pre-commit and pre-push now run for every worktree of this repo."
echo "  pre-commit is advisory. pre-push blocks a push on a lint finding — see each script's header."
echo "  Undo with: ./git-hooks/install.sh --uninstall"
