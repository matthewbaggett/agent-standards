#!/usr/bin/env bash
# List issues, or search them, one line for each.
#
# Answers: which issues match this state, label, milestone, or text? It replaces `fj issue search`
# and `tea issues list`. See docs/Topics/Forgejo-Scripts.md. A pull request is not an issue here.
# For pull requests, see forgejo-pr-list.sh.
#
# Output, tab-separated, no header, newest first: index, title, state, labels, milestone.
#   labels     label names, comma-separated. Empty when none.
#   milestone  the milestone title. Empty when none.
# --label takes a name and may repeat. An issue must carry every label. --milestone takes a title
# or a numeric id. --query is a text search over the title and the body. The server filters, and
# the script filters again, because the server returns every issue for a label or a milestone that
# does not exist. Titles lose any tab or newline. --limit keeps the newest <n> rows.
#
# Tools: `fj issue search` prints only `#n: title (by user)`, and `fj` has no raw API. So the
# order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-issue-list.sh [--state open|closed|all] [--label <name>]... [--milestone <title>] [--query <text>] [--limit <n>] [--repo owner/name]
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
query=""
limit=0
repo=""
labels=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --state) [ $# -ge 2 ] || usage; state="$2"; shift 2 ;;
    --label) [ $# -ge 2 ] || usage; labels+=("$2"); shift 2 ;;
    --milestone) [ $# -ge 2 ] || usage; milestone="$2"; shift 2 ;;
    --query) [ $# -ge 2 ] || usage; query="$2"; shift 2 ;;
    --limit) [ $# -ge 2 ] || usage; limit="$2"; shift 2 ;;
    *) usage ;;
  esac
done
case "$state" in open | closed | all) ;; *) usage ;; esac
[[ "$limit" =~ ^[0-9]+$ ]] || usage

# enc <text>: percent-encode text for a query string.
enc() { jq -rn --arg v "$1" '$v | @uri'; }

forgejo_resolve_repo "$repo"

qs="type=issues&state=$state"
if [ "${#labels[@]}" -gt 0 ]; then
  joined="$(printf '%s,' "${labels[@]}")"
  qs+="&labels=$(enc "${joined%,}")"
fi
[ -z "$milestone" ] || qs+="&milestones=$(enc "$milestone")"
[ -z "$query" ] || qs+="&q=$(enc "$query")"

forgejo_api_pages "repos/$FORGEJO_REPO/issues?$qs"

lj="[]"
if [ "${#labels[@]}" -gt 0 ]; then lj="$(printf '%s\n' "${labels[@]}" | jq -R . | jq -sc .)"; fi

# The server filters too, but it ignores a label or a milestone that does not exist, and then it
# returns every issue. So the script filters again on its own side.
jq -r --argjson limit "$limit" --argjson want "$lj" --arg ms "$milestone" '
  sort_by(.number) | reverse
  | map(select(
      ([.labels[]?.name] as $have | all($want[]; . as $w | $have | index($w) != null))
      and ($ms == "" or (.milestone.title // "") == $ms or ((.milestone.id // "") | tostring) == $ms)))
  | (if $limit > 0 then .[0:$limit] else . end)
  | .[]
  | [ (.number | tostring),
      (.title // ""),
      (.state // ""),
      ([.labels[]?.name] | join(",")),
      (.milestone.title // "") ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean

forgejo_tool_line
