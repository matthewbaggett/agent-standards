#!/usr/bin/env bash
# Write to one issue: create, edit, label, close, or comment.
#
# Answers: how do I change the tracker without naming a tool? See docs/Topics/Forgejo-Scripts.md.
#
# The script hands each call to the `vcs` binary. The binary lints the text, adds the trace line,
# and picks the driver. The script keeps its usage text, its output, and its exit codes.
#
# Output, tab-separated, no header:
#   create    index, url
#   comment   comment-id, url
#   edit      ok
#   label     ok
#   close     ok
#
# Text always comes from a file, never from the command line. `edit --body-file` rewrites the whole
# body of the issue. A finding of the prose lint sends nothing (exit 65). A missing binary exits 69.
#
# `--trace <skill>[:<step>]` fills the skill and the step of the trace line. `$FORGEJO_TRACE` is
# the fallback. An exact claim line gets no trace line.
#
# Usage: forgejo-issue.sh create <title> --body-file <file> [--repo owner/name]
#        forgejo-issue.sh edit <n> [--title <title>] [--milestone <title|id|none>] [--body-file <file>] [--repo owner/name]
#        forgejo-issue.sh label <n> [--add <label>]... [--rm <label>]... [--repo owner/name]
#        forgejo-issue.sh close <n> [--repo owner/name]
#        forgejo-issue.sh comment <n> --body-file <file> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or a label or milestone is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = no usable driver, or the binary is missing.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
. "$here/vcs-bin-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  create | edit | label | close | comment) ;;
  *) usage ;;
esac

args=()
add=()
rm=()
while [ $# -gt 0 ]; do
  case "$1" in
    --trace) export VCS_TRACE="${2:?}"; shift 2 ;;
    --add) [ "$verb" = label ] || usage; add+=("${2:?}"); shift 2 ;;
    --rm) [ "$verb" = label ] || usage; rm+=("${2:?}"); shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done

# join_list <name>...: print the names as one list, separated by commas.
join_list() {
  local IFS=,
  printf '%s' "$*"
}

# run_ok <noun> <verb> [argument]...: run the binary, and print `ok` when it succeeds. The old
# script printed `ok` for each write that had no row of output.
run_ok() {
  local rc=0
  "$VCS_BINARY" "$@" || rc=$?
  [ "$rc" -eq 0 ] || exit "$rc"
  echo ok
}

case "$verb" in
  create) vcs_exec "vcs-issue.sh" issue create ${args[@]+"${args[@]}"} ;;
  comment) vcs_exec "vcs-issue.sh" comment add ${args[@]+"${args[@]}"} ;;
esac

vcs_prepare "vcs-issue.sh"
case "$verb" in
  edit) run_ok issue edit ${args[@]+"${args[@]}"} ;;
  close) run_ok issue edit ${args[@]+"${args[@]}"} --state closed ;;
  label)
    [ "${#add[@]}" -gt 0 ] && args+=(--add-label "$(join_list "${add[@]}")")
    [ "${#rm[@]}" -gt 0 ] && args+=(--rm-label "$(join_list "${rm[@]}")")
    run_ok issue edit ${args[@]+"${args[@]}"}
    ;;
esac
