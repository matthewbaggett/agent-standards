#!/usr/bin/env bash
# The checked replacement for a bare `git merge`. It works with a Forgejo remote and with a
# GitHub remote.
#
# Usage: vcs-merge.sh [-C <dir>] <git merge arguments>...
#
# The script runs `vcs git merge` of the vcs binary. The binary does the work. A merge that
# makes a commit runs these checks in order, and it stops at the first failure:
#
#   1. no --no-verify
#   2. the branch is not main or master. Merge origin/main into your branch, never the other way
#   3. the message, when the arguments hold one, has no AI-attribution line and passes the lint
#   4. the wiring holds (check-wiring.sh --ci), when the project has it
#   5. scripts/vcs-checks.sh merge, when the project has it
#
# A branch can fail the wiring check because it lacks what origin/main has just gained, such as
# the skill and command links of a new skill. Refusing that merge would block the merge that
# fixes the wiring. So when the check fails before the merge, and the working tree is clean, the
# binary runs the merge anyway, then runs the check again on the merged result. The merge stays
# only when the check now passes. When it still fails, the binary puts the branch back at the
# commit it had, and exits with 1. The wiring failure was then not main's to fix. A merge that
# stops on a conflict stays in progress. `--continue` runs the wiring check on the resolved
# tree, and refuses when it fails.
#
# `--abort` and `--quit` skip the checks. `--continue` runs only the wiring check. They make no
# commit of their own choice. The script prints the whole result of `git merge` and exits with
# its exit code. Run it as its own Bash call, and read the full result. A conflict is a non-zero
# exit. Set `VCS_BIN` to use a binary that is not on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 65 the message fails,
# 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-merge.sh" git merge "$@"
