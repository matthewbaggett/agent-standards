#!/usr/bin/env bash
# The checked replacement for a bare `git commit`. It works with a Forgejo remote and with a
# GitHub remote.
#
# Usage: vcs-commit.sh [-C <dir>] <git commit arguments>...
#
# The script runs `vcs git commit` of the vcs binary. The binary does the work. It runs these
# checks in order, and it stops at the first one that fails:
#
#   1. no --no-verify, and no `-n`
#   2. the branch is not main or master
#   3. the branch name passes scripts/lint-branch-name.sh, when the project has it
#   4. the message has no AI-attribution line
#   5. the message passes the prose lint, when the project has .vale.ini and vale
#   6. the wiring holds (check-wiring.sh --ci), when the project has it
#   7. scripts/vcs-checks.sh commit, when the project has it. The project names ShellCheck and
#      any other check there
#
# Then it runs `git commit` with the same arguments and prints the whole result. It exits with
# the exit code of `git commit`. Run it as its own Bash call. Read the full result before the
# next step. See docs/Topics/VCS.md § Run the commit alone. Set `VCS_BIN` to use a binary that
# is not on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 65 the message fails,
# 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-commit.sh" git commit "$@"
