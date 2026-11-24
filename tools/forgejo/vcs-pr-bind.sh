#!/usr/bin/env bash
# Find the pull request of a branch and print what a session needs to start work on it: the state,
# the CI word, and each red job.
#
# Answers: which pull request is this branch, and is it green? It is the Forgejo form of the
# desktop app's "bind a pull request". The app binds through `gh`, and it rejects a git.grey.ooo
# address. This script reads the same facts through the Forgejo scripts. See
# docs/Topics/Forgejo-Scripts.md. It only reads. It starts no watcher and sends nothing.
#
# Output, tab-separated, no header. The first column names the row.
#   pr   index, state, draft, mergeable, ci, head-sha, url. One row, as forgejo-pr-status.sh gives
#        it, with the index in front.
#   red  run-id, job-id, job-name, first-error. One row for each red job, as forgejo-ci-failed.sh
#        gives it. No row when no job is red. Read the log of a row with forgejo-ci-log.sh <job-id>.
# A line on stderr says how to wait on the pull request: watch-pr.sh <index>.
#
# The branch comes from --branch, or from the current branch of the checkout. Only an open pull
# request counts. When two open pull requests share a head branch, the script takes the newest
# and says so on stderr. A pull request index as the argument skips the search.
#
# Tools: the script calls forgejo-pr-status.sh and forgejo-ci-failed.sh. They pick the tool. The
# search reads the open pull requests with `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl
# forces one tool.
#
# The script runs `vcs pr bind` of the vcs binary when the binary has that verb. A machine with
# no binary keeps the old path below. A later release drops the old path.
#
# Usage: forgejo-pr-bind.sh [<index>] [--branch <name>] [--repo owner/name]
# Exit 0  = printed the rows.
# Exit 1  = no open pull request for the branch, or a call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" pr bind --probe 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-pr-bind.sh" pr bind "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

n=""
branch=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --branch) [ $# -ge 2 ] || usage; branch="$2"; shift 2 ;;
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$n" ] || usage; n="$1"; shift ;;
  esac
done
[ -z "$n" ] || [[ "$n" =~ ^[0-9]{1,6}$ ]] || usage
[ -z "$n" ] || [ -z "$branch" ] || usage

repo_args=()
[ -z "$repo" ] || repo_args=(--repo "$repo")

if [ -z "$n" ]; then
  [ -n "$branch" ] || branch="$(git branch --show-current 2>/dev/null || true)"
  [ -n "$branch" ] || forgejo_die "$FORGEJO_EX_FAIL" "no current branch. Pass an index or --branch <name>"
  forgejo_resolve_repo "$repo"
  forgejo_api_pages "repos/$FORGEJO_REPO/pulls?state=open"
  matches="$(jq -r --arg b "$branch" '[.[] | select(.head.ref == $b)] | sort_by(.number) | reverse | .[].number' <<<"$FORGEJO_BODY")"
  [ -n "$matches" ] || forgejo_die "$FORGEJO_EX_FAIL" "no open pull request has the head branch $branch"
  n="$(head -n1 <<<"$matches")"
  [ "$(wc -l <<<"$matches" | tr -d ' ')" -eq 1 ] \
    || echo "forgejo: more than one open pull request has the head branch $branch. Took the newest, $n" >&2
fi

status="$("$here/forgejo-pr-status.sh" "$n" ${repo_args[@]+"${repo_args[@]}"})"
# A non-blank separator keeps the empty conflicted_files column in place.
IFS=$'\037' read -r _ _ _ _ _ sha _ <<<"$(tr '\t' '\037' <<<"$status")"
reds="$("$here/forgejo-ci-failed.sh" "$n" ${repo_args[@]+"${repo_args[@]}"})"

printf 'pr\t%s\t%s\n' "$n" "$status"
if [ -n "$reds" ]; then
  while IFS= read -r row; do
    printf 'red\t%s\n' "$row"
  done <<<"$reds"
fi
echo "forgejo: bound pull request $n at ${sha:0:7}. To wait on it, run watch-pr.sh $n" >&2
