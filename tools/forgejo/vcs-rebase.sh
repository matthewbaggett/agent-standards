#!/usr/bin/env bash
# The checked replacement for a bare `git rebase`. It works with a Forgejo remote and with a
# GitHub remote.
#
# Usage: vcs-rebase.sh [-C <dir>] <git rebase arguments>...
#
# The script runs `vcs git rebase` of the vcs binary. The binary does the work. A rebase
# rewrites commits. Pushing a rewritten branch needs a force-push, and a force-push is off the
# table. So the binary refuses a rebase of a branch that origin already holds. Merge origin/main
# into that branch instead: vcs-merge.sh origin/main. A branch that origin does not hold yet can
# rebase.
#
# It runs these checks in order, and it stops at the first one that fails:
#
#   1. no --no-verify, and no interactive flag (-i, --interactive). Nobody answers an editor
#   2. the branch is not main or master
#   3. origin does not hold the branch
#   4. the wiring holds (check-wiring.sh --ci), when the project has it
#   5. scripts/vcs-checks.sh rebase, when the project has it
#
# `--abort`, `--continue`, `--skip`, and `--quit` skip the checks. The script prints the whole
# result of `git rebase` and exits with its exit code. Run it as its own Bash call. Set
# `VCS_BIN` to use a binary that is not on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-rebase.sh" git rebase "$@"
