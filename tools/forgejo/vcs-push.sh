#!/usr/bin/env bash
# The checked replacement for a bare `git push`. It works with a Forgejo remote and with a
# GitHub remote.
#
# Usage: vcs-push.sh [-C <dir>] <git push arguments>...
#
# The script runs `vcs git push` of the vcs binary. The binary does the work. It runs these
# checks in order, and it stops at the first one that fails:
#
#   1. no force-push of any form (--force, -f, --force-with-lease, +refspec), and no --no-verify
#   2. the wiring holds (check-wiring.sh --ci), when the project has it
#   3. scripts/vcs-checks.sh push, when the project has it
#
# With no arguments it adds `-u origin <branch>` when the branch has no upstream. After a push it
# prints how to open the pull request on the host. It prints the whole result of `git push` and
# exits with its exit code. Run it as its own Bash call. Set `VCS_BIN` to use a binary that is not
# on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-push.sh" git push "$@"
