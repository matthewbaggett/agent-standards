#!/usr/bin/env bash
# The checked replacement for a bare `git commit`. It works with a Forgejo remote and with a
# GitHub remote. It reads the address of `origin` to tell them apart. See vcs-host.sh.
#
# Usage: vcs-commit.sh [-C <dir>] <git commit arguments>...
#
# It runs these checks in order, and it stops at the first one that fails:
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
# next step. See docs/Topics/VCS.md § Run the commit alone.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 65 the message fails.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-host.sh
. "$here/vcs-host.sh"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit 0
fi

if [ "${1:-}" = "-C" ]; then
  [ $# -ge 2 ] || vcs_die "$VCS_EX_USAGE" "-C needs a directory"
  vcs_cd "$2"
  shift 2
fi
vcs_in_repo

vcs_check_flags "$@"
for a in "$@"; do
  # A short-flag cluster: the letters before m, F, C, c, or S can hold -n. A letter after one of
  # those starts that flag's value, as in -mnote.
  case "$a" in
    --*) continue ;;
    -?*) cl="${a#-}"; pre="${cl%%[mFCcS]*}"
         case "$pre" in
           *n*) vcs_die "$VCS_EX_USAGE" "-n skips the git hooks, as --no-verify does. Drop the flag and run the script again. If a hook fails, read what it reports and fix that. To run one hook alone: git hook run pre-commit. VCS.md § Before you commit." ;;
         esac ;;
  esac
done
vcs_check_ok "no-hook-bypass"

# An amend or a --no-edit commit has no message in the arguments. The checks still run.
msg="$(vcs_message_file "$@")"
trap 'rm -f "$msg"' EXIT

vcs_check_not_default "commit"
vcs_check_branch_name
if [ -s "$msg" ]; then
  vcs_check_text "$msg" "commit message"
else
  vcs_check_skip "attribution" "no message in the arguments"
  vcs_check_skip "prose" "no message in the arguments"
fi
vcs_check_wiring
vcs_check_project commit

vcs_note "host=$(vcs_host)"
rc=0
vcs_run commit "$@" || rc=$?
exit "$rc"
