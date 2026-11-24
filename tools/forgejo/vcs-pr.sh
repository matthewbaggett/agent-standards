#!/usr/bin/env bash
# Write to one pull request: create, edit, ready, draft, close, merge, comment, or rebase.
#
# Answers: how do I change a pull request without naming a tool? See docs/Topics/Forgejo-Scripts.md.
#
# The script hands each call to the `vcs` binary. The binary lints the text, adds the trace line,
# and picks the driver. The script keeps its usage text, its output, and its exit codes.
#
# Output, tab-separated, no header:
#   create    index, url
#   comment   comment-id, url
#   edit      ok
#   ready     ok
#   draft     ok
#   close     ok
#   merge     ok
#   rebase    ok, or `already` when the box has a tick
#
# Text always comes from a file, never from the command line. A finding of the prose lint sends
# nothing (exit 65). A missing binary exits 69. A draft is a title that starts with `WIP: `. The
# binary writes the prefix.
#
# `create` takes the current branch as the head branch when `--head` is missing. The base branch
# is the one the binary picks when `--base` is missing.
#
# `--trace <skill>[:<step>]` fills the skill and the step of the trace line. `$FORGEJO_TRACE` is
# the fallback. An exact claim line gets no trace line.
#
# `rebase` ticks the rebase box of a Renovate pull request: the line that holds
# `<!-- rebase-check -->`. Renovate then rebases the branch and pushes, so CI runs again. A body
# with no such line is an error.
#
# Usage: forgejo-pr.sh create <title> --body-file <file> [--base <branch>] [--head <branch>] [--draft] [--repo owner/name]
#        forgejo-pr.sh edit <n> [--title <title>] [--body-file <file>] [--base <branch>] [--repo owner/name]
#        forgejo-pr.sh ready <n> [--repo owner/name]
#        forgejo-pr.sh draft <n> [--repo owner/name]
#        forgejo-pr.sh close <n> [--repo owner/name]
#        forgejo-pr.sh merge <n> [--method merge|rebase|rebase-merge|squash] [--delete-branch] [--repo owner/name]
#        forgejo-pr.sh comment <n> --body-file <file> [--repo owner/name]
#        forgejo-pr.sh rebase <n> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the pull request is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = no usable driver, or the binary is missing.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  create | edit | ready | draft | close | merge | comment | rebase) ;;
  *) usage ;;
esac

args=()
head_branch=""
while [ $# -gt 0 ]; do
  case "$1" in
    --trace) export VCS_TRACE="${2:?}"; shift 2 ;;
    --head)
      [ "$verb" = create ] || usage
      head_branch="${2:?}"
      shift 2
      ;;
    *) args+=("$1"); shift ;;
  esac
done

case "$verb" in
  create)
    if [ -z "$head_branch" ]; then
      head_branch="$(git symbolic-ref --short HEAD 2>/dev/null || true)"
      if [ -z "$head_branch" ]; then
        echo "forgejo-pr.sh: no current branch. Pass --head <branch>" >&2
        exit 64
      fi
    fi
    vcs_exec "vcs-pr.sh" pr create ${args[@]+"${args[@]}"} --head "$head_branch"
    ;;
  comment) vcs_exec "vcs-pr.sh" comment add ${args[@]+"${args[@]}"} ;;
  rebase) vcs_exec "vcs-pr.sh" pr rebase ${args[@]+"${args[@]}"} ;;
esac

vcs_prepare "vcs-pr.sh"
vcs_run_ok pr "$verb" ${args[@]+"${args[@]}"}
