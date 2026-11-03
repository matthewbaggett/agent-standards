#!/usr/bin/env bash
# The checked replacement for a bare `git push`. It works with a Forgejo remote and with a
# GitHub remote. It reads the address of `origin` to tell them apart. See vcs-host.sh.
#
# Usage: vcs-push.sh [-C <dir>] [<git push arguments>...]
#
# It runs these checks in order, and it stops at the first one that fails:
#
#   1. no force-push (--force, --force-with-lease, --force-if-includes, -f, +refspec)
#   2. no --no-verify
#   3. the wiring holds (check-wiring.sh --ci), when the project has it
#   4. scripts/vcs-checks.sh push, when the project has it
#
# Then it runs `git push` and prints the whole result. With no arguments it pushes the current
# branch, and it adds `-u origin <branch>` when the branch has no upstream. After a good push of
# a branch that is not the default branch, it prints how to open the pull request on the host.
# It exits with the exit code of `git push`. Run it as its own Bash call.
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
vcs_in_repo

vcs_check_flags "$@"
for a in "$@"; do
  case "$a" in
    --force | --force-with-lease | --force-with-lease=* | --force-if-includes | -f | +?*)
      vcs_die "$VCS_EX_USAGE" "force-push is off the table. Update the pull request with new commits on top. To fix a conflict, merge origin/main and push. VCS.md § Working agreement mode." ;;
    --*) ;;
    -?*) case "${a#-}" in *f*) vcs_die "$VCS_EX_USAGE" "force-push is off the table. Update the pull request with new commits on top. VCS.md § Working agreement mode." ;; esac ;;
  esac
done
vcs_check_ok "no-force"

vcs_check_wiring
vcs_check_project push

branch="$(vcs_branch)"
args=("$@")
if [ "${#args[@]}" -eq 0 ] && [ -n "$branch" ]; then
  # A branch cut from origin/main tracks origin/main, and a plain push then refuses. So the
  # upstream must carry the name of the branch. Any other upstream gets a new one.
  upstream="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  if [ -n "$upstream" ] && [ "${upstream#*/}" = "$branch" ]; then
    args=()
  else
    args=(-u origin "$branch")
  fi
fi

vcs_note "host=$(vcs_host)"
rc=0
vcs_run push ${args[@]+"${args[@]}"} || rc=$?
if [ "$rc" -eq 0 ] && [ -n "$branch" ] && [ "$branch" != "$(vcs_default_branch)" ]; then
  vcs_pr_hint "$branch"
fi
exit "$rc"
