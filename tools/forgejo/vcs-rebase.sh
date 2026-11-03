#!/usr/bin/env bash
# The checked replacement for a bare `git rebase`. It works with a Forgejo remote and with a
# GitHub remote. See vcs-host.sh.
#
# Usage: vcs-rebase.sh [-C <dir>] <git rebase arguments>...
#
# A rebase rewrites commits. Pushing a rewritten branch needs a force-push, and a force-push is
# off the table. So the script refuses a rebase of a branch that origin already holds. Merge
# origin/main into that branch instead: vcs-merge.sh origin/main. A branch that origin does not
# hold yet can rebase.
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
# result of `git rebase` and exits with its exit code. Run it as its own Bash call.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag.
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
[ $# -ge 1 ] || vcs_die "$VCS_EX_USAGE" "usage: vcs-rebase.sh [-C <dir>] <git rebase arguments>"
vcs_in_repo

vcs_check_flags "$@"
control=0
for a in "$@"; do
  case "$a" in
    --abort | --continue | --skip | --quit) control=1 ;;
    -i | --interactive) vcs_die "$VCS_EX_USAGE" "an interactive rebase waits for an editor, and nobody answers it. Use a plain rebase." ;;
  esac
done
vcs_check_ok "no-hook-bypass"

if [ "$control" -eq 0 ]; then
  vcs_check_not_default "rebase"
  branch="$(vcs_branch)"
  if [ -n "$branch" ] && git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    vcs_die "$VCS_EX_FAIL" "origin already holds $branch. A rebase would need a force-push, and a force-push is off the table. Merge instead: vcs-merge.sh origin/$(vcs_default_branch). VCS.md § Updating a branch from main."
  fi
  vcs_check_ok "branch-not-pushed"
  vcs_check_wiring
  vcs_check_project rebase
fi

vcs_note "host=$(vcs_host)"
rc=0
vcs_run rebase "$@" || rc=$?
exit "$rc"
