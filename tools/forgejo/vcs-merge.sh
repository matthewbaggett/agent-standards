#!/usr/bin/env bash
# The checked replacement for a bare `git merge`. It works with a Forgejo remote and with a
# GitHub remote. See vcs-host.sh.
#
# Usage: vcs-merge.sh [-C <dir>] <git merge arguments>...
#
# A merge that makes a commit runs these checks in order, and it stops at the first failure:
#
#   1. no --no-verify
#   2. the branch is not main or master. Merge origin/main into your branch, never the other way
#   3. the message, when the arguments hold one, has no AI-attribution line and passes the lint
#   4. the wiring holds (check-wiring.sh --ci), when the project has it
#   5. scripts/vcs-checks.sh merge, when the project has it
#
# `--abort`, `--continue`, and `--quit` skip the checks. They make no commit of their own
# choice. The script prints the whole result of `git merge` and exits with its exit code. Run it
# as its own Bash call, and read the full result. A conflict is a non-zero exit.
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
[ $# -ge 1 ] || vcs_die "$VCS_EX_USAGE" "usage: vcs-merge.sh [-C <dir>] <git merge arguments>"
vcs_in_repo

vcs_check_flags "$@"
vcs_check_ok "no-hook-bypass"

control=0
for a in "$@"; do
  case "$a" in --abort | --continue | --quit) control=1 ;; esac
done

if [ "$control" -eq 0 ]; then
  vcs_check_not_default "merge"
  msg="$(vcs_message_file "$@")"
  trap 'rm -f "$msg"' EXIT
  if [ -s "$msg" ]; then
    vcs_check_text "$msg" "merge message"
  else
    vcs_check_skip "attribution" "no message in the arguments"
    vcs_check_skip "prose" "no message in the arguments"
  fi
  vcs_check_wiring
  vcs_check_project merge
fi

vcs_note "host=$(vcs_host)"
rc=0
vcs_run merge "$@" || rc=$?
exit "$rc"
