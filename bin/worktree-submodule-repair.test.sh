#!/usr/bin/env bash
# Tests repair_empty_submodules of bin/worktree-create.sh: a submodule cloned with no files checked out.
set -eu
AS=${1:-$(cd "$(dirname "$0")/.." && pwd)}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q "$T/sub" && echo hi > "$T/sub/CLAUDE.md" && git -C "$T/sub" add . && git -C "$T/sub" commit -qm init
git init -q "$T/super" && cd "$T/super"
git -c protocol.file.allow=always submodule add -q "$T/sub" sm >/dev/null 2>&1
git commit -qm add
# Break it the way the worktree broke: files gone, deletions staged.
git -C sm rm -rqf . >/dev/null
[ ! -e sm/CLAUDE.md ] || { echo "setup failed"; exit 1; }
# Pull the function out of the script under test and run it.
sed -n '/^repair_empty_submodules() {/,/^}/p' "$AS/bin/worktree-create.sh" > "$T/fn.sh"
# shellcheck source=/dev/null
. "$T/fn.sh"
repair_empty_submodules "$T/super"
if [ -f sm/CLAUDE.md ]; then echo "PASS: repaired"; else echo "FAIL: still empty"; exit 1; fi
# A submodule with files is left alone.
echo keep > sm/extra.txt
repair_empty_submodules "$T/super"
if [ -f sm/extra.txt ]; then echo "PASS: populated submodule untouched"; else echo "FAIL: touched"; exit 1; fi
