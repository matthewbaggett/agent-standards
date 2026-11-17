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
# A branch can fail the wiring check because it lacks what origin/main has just gained, such as
# the skill and command links of a new skill. Refusing that merge would block the merge that
# fixes the wiring. So when the check fails before the merge, and the working tree is clean, the
# script runs the merge anyway, then runs the check again on the merged result. The merge stays
# only when the check now passes. When it still fails, the script puts the branch back at the
# commit it had, and exits with 1. The wiring failure was then not main's to fix. A merge that
# stops on a conflict stays in progress. `--continue` runs the wiring check on the resolved
# tree, and refuses when it fails.
#
# `--abort` and `--quit` skip the checks. `--continue` runs only the wiring check. They make no
# commit of their own choice. The script prints the whole result of `git merge` and exits with its exit code. Run it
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
  wiring_rc=0
  vcs_wiring_run || wiring_rc=$?
  case "$wiring_rc" in
    0) vcs_check_ok "wiring" ;;
    2) vcs_check_skip "wiring" "$VCS_WIRING_OUT" ;;
    *)
      # The wiring fails before the merge. A merge of main can be the fix, so try it.
      if [ -n "$(git status --porcelain --untracked-files=no)" ] || git rev-parse -q --verify MERGE_HEAD >/dev/null; then
        printf '%s\n' "$VCS_WIRING_OUT" >&2
        vcs_die "$VCS_EX_FAIL" "check wiring failed in $VCS_WIRING_TOP, and the tree has changes or a merge in progress, so the script cannot try the merge. Commit or set the changes aside first."
      fi
      heal=1
      printf '%s\n' "$VCS_WIRING_OUT" >&2
      vcs_note "check wiring failed before the merge. The script runs the merge, then checks the wiring on the result."
      ;;
  esac
  vcs_check_project merge
elif printf '%s\n' "$@" | grep -qx -- '--continue'; then
  vcs_check_wiring
fi

vcs_note "host=$(vcs_host)"
before="$(git rev-parse -q --verify HEAD || true)"
rc=0
vcs_run merge "$@" || rc=$?

if [ "${heal:-0}" -eq 1 ] && [ "$rc" -eq 0 ]; then
  if vcs_wiring_run; then
    vcs_check_ok "wiring (after the merge)"
  else
    printf '%s\n' "$VCS_WIRING_OUT" >&2
    if [ -n "$before" ]; then git reset -q --hard "$before"; fi
    vcs_die "$VCS_EX_FAIL" "check wiring still fails after the merge. The script put the branch back. The merge does not fix the wiring."
  fi
fi
exit "$rc"
