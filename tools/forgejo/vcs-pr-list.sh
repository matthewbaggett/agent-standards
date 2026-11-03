#!/usr/bin/env bash
# List pull requests, one line for each.
#
# Answers: which pull requests are open, and what state is each in? See
# docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header, newest first: index, title, head, base, mergeable, ci, labels,
# milestone.
#   head, base  branch names.
#   mergeable   true or false, as Forgejo reports it.
#   ci          empty, unless --ci is set. Then it is failure, pending, warning, success, or none, as
#               forgejo-pr-status.sh gives it. It costs one more request for each pull request.
#   labels      label names, comma-separated. Empty when none.
#   milestone   the milestone title. Empty when none.
# --label and --milestone keep only the pull requests that match. A repeated --label keeps only
# pull requests that carry every label. The script filters on its own side, after it reads every
# page, so the filter works the same for each tool. Titles lose any tab or newline.
# --limit keeps the newest <n> rows after the filter.
#
# Tools: `fj pr` has no list with these columns, and `fj` has no raw API. So the order is
# `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-pr-list.sh [--state open|closed|all] [--label <name>]... [--milestone <title>] [--ci] [--limit <n>] [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

state="open"
milestone=""
want_ci=0
limit=0
repo=""
labels=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --state) [ $# -ge 2 ] || usage; state="$2"; shift 2 ;;
    --label) [ $# -ge 2 ] || usage; labels+=("$2"); shift 2 ;;
    --milestone) [ $# -ge 2 ] || usage; milestone="$2"; shift 2 ;;
    --limit) [ $# -ge 2 ] || usage; limit="$2"; shift 2 ;;
    --ci) want_ci=1; shift ;;
    *) usage ;;
  esac
done
case "$state" in open | closed | all) ;; *) usage ;; esac
[[ "$limit" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api_pages "repos/$FORGEJO_REPO/pulls?state=$state"

lj="[]"
if [ "${#labels[@]}" -gt 0 ]; then lj="$(printf '%s\n' "${labels[@]}" | jq -R . | jq -sc .)"; fi

rows="$(jq -c --argjson want "$lj" --arg ms "$milestone" --argjson limit "$limit" '
  sort_by(.number) | reverse
  | map(select(
      ([.labels[]?.name] as $have | all($want[]; . as $w | $have | index($w) != null))
      and ($ms == "" or (.milestone.title // "") == $ms)))
  | (if $limit > 0 then .[0:$limit] else . end)
  | .[]' <<<"$FORGEJO_BODY")"

# Build the text in a variable, not in a pipe. A pipe would run the loop in a subshell and lose
# FORGEJO_USED, which the tool line needs.
text=""
while IFS= read -r row; do
  [ -n "$row" ] || continue
  ci=""
  if [ "$want_ci" -eq 1 ]; then
    forgejo_ci_summary "$(jq -r '.head.sha' <<<"$row")"
    ci="$FORGEJO_CI"
  fi
  line="$(jq -r --arg ci "$ci" '
    [ (.number | tostring),
      (.title // ""),
      (.head.ref // ""),
      (.base.ref // ""),
      ((.mergeable // false) | tostring),
      $ci,
      ([.labels[]?.name] | join(",")),
      (.milestone.title // "") ]
    | map(tostring | gsub("[\t\n\r]"; " "))
    | join("\t")' <<<"$row")"
  text+="$line"$'\n'
done <<<"$rows"
[ -z "$text" ] || printf '%s' "$text" | forgejo_clean

forgejo_tool_line
