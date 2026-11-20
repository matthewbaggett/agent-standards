#!/usr/bin/env bash
# The checked replacement for a bare `git branch`, `git switch -c`, and `git checkout -b`. It
# works with a Forgejo remote and with a GitHub remote. See vcs-host.sh.
#
# Usage: vcs-branch.sh [-C <dir>] create <name> [<start-point>]
#        vcs-branch.sh [-C <dir>] switch <name>
#        vcs-branch.sh [-C <dir>] rename [<old>] <new>
#        vcs-branch.sh [-C <dir>] delete <name> [--remote] [--force]
#        vcs-branch.sh [-C <dir>] list
#
# `create` checks the name against scripts/lint-branch-name.sh, when the project has it, then
# runs `git switch -c <name> <start-point>`. With no start point it uses origin/<default
# branch>, or HEAD when origin has none. `rename` checks the new name the same way. `delete`
# refuses the current branch and the default branch. It runs `git branch -d`, which refuses an
# unmerged branch. `--force` runs `git branch -D`. `--remote` also runs `git push origin
# --delete <name>`. `list` runs `git branch -vv`. It prints the whole result of the git command
# and exits with its exit code.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-host.sh
. "$here/vcs-host.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "${1:-64}"
}

[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && usage 0

if [ "${1:-}" = "-C" ]; then
  [ $# -ge 2 ] || vcs_die "$VCS_EX_USAGE" "-C needs a directory"
  vcs_cd "$2"
  shift 2
fi
[ $# -ge 1 ] || usage
vcs_in_repo
verb="$1"
shift

# vcs_name_ok <name>: the project's branch name check, on a name that is not the current branch.
name_ok() {
  local top out
  top="$(vcs_top || true)"
  if [ -n "$top" ] && [ -x "$top/scripts/lint-branch-name.sh" ]; then
    if ! out="$("$top/scripts/lint-branch-name.sh" "$1" 2>&1)"; then
      printf '%s\n' "$out" >&2
      vcs_die "$VCS_EX_FAIL" "check branch-name failed for '$1'"
    fi
    vcs_check_ok "branch-name"
  else
    vcs_check_skip "branch-name" "no scripts/lint-branch-name.sh"
  fi
}

rc=0
case "$verb" in
  create)
    [ $# -ge 1 ] && [ $# -le 2 ] || usage
    case "$1" in -*) vcs_die "$VCS_EX_USAGE" "a branch name can't start with a dash: $1" ;; esac
    name_ok "$1"
    start="${2:-}"
    if [ -z "$start" ]; then
      d="$(vcs_default_branch)"
      if git show-ref --verify --quiet "refs/remotes/origin/$d"; then start="origin/$d"; else start=HEAD; fi
    fi
    vcs_note "host=$(vcs_host)"
    vcs_run switch --no-track -c "$1" "$start" || rc=$? ;;
  switch)
    [ $# -eq 1 ] || usage
    vcs_note "host=$(vcs_host)"
    vcs_run switch "$1" || rc=$? ;;
  rename)
    [ $# -ge 1 ] && [ $# -le 2 ] || usage
    # One argument renames the current branch.
    if [ $# -eq 1 ]; then
      cur="$(vcs_branch)"
      [ -n "$cur" ] || vcs_die "$VCS_EX_FAIL" "detached head: name the branch to rename"
      set -- "$cur" "$1"
    fi
    case "$2" in -*) vcs_die "$VCS_EX_USAGE" "a branch name can't start with a dash: $2" ;; esac
    name_ok "$2"
    vcs_run branch -m "$1" "$2" || rc=$? ;;
  delete)
    [ $# -ge 1 ] || usage
    name="$1"
    shift
    remote=0 force=0
    for a in "$@"; do
      case "$a" in
        --remote) remote=1 ;;
        --force) force=1 ;;
        *) usage ;;
      esac
    done
    d="$(vcs_default_branch)"
    if [ "$name" = "$d" ] || [ "$name" = main ] || [ "$name" = master ]; then
      vcs_die "$VCS_EX_FAIL" "refusing to delete the default branch $name"
    fi
    if [ "$name" = "$(vcs_branch)" ]; then
      vcs_die "$VCS_EX_FAIL" "refusing to delete the current branch $name. Switch to another branch first."
    fi
    vcs_check_ok "not-default-or-current"
    if [ "$force" -eq 1 ]; then flag=-D; else flag=-d; fi
    vcs_run branch "$flag" "$name" || rc=$?
    if [ "$rc" -eq 0 ] && [ "$remote" -eq 1 ]; then
      vcs_run push origin --delete "$name" || rc=$?
    fi ;;
  list)
    vcs_run branch -vv || rc=$? ;;
  *) usage ;;
esac
exit "$rc"
