#!/usr/bin/env bash
# Print one issue: a header row, a blank line, then the body.
#
# Answers: what does this issue say, and what are its state, labels, and milestone? See
# docs/Topics/Forgejo-Scripts.md. It works for a pull request too, because Forgejo stores a pull
# request as an issue. For the merge state of a pull request, see forgejo-pr-status.sh.
#
# Output:
#   Line 1, tab-separated: index, title, state, labels, milestone, id, url.
#     labels     label names, comma-separated. Empty when none.
#     milestone  the milestone title. Empty when none.
#     id         the global id of the issue, which differs from the index.
#   Line 2 is blank.
#   Line 3 on is the body, as written, with its own newlines, and one newline at the end.
#
# Tools: `fj issue view` prints no id and no comment id, and `fj` has no raw API. So the order is
# `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-issue-view.sh <n> [--repo owner/name]
# Exit 0  = printed the issue.
# Exit 1  = the call failed, or the issue is not found.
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

n=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$n" ] || usage; n="$1"; shift ;;
  esac
done
[[ "$n" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api "repos/$FORGEJO_REPO/issues/$n"
jq -e 'type == "object" and has("number")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
  || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return issue $n"

{
  jq -r '
    [ (.number | tostring),
      (.title // ""),
      (.state // ""),
      ([.labels[]?.name] | join(",")),
      (.milestone.title // ""),
      (.id | tostring),
      (.html_url // "") ]
    | map(tostring | gsub("[\t\n\r]"; " "))
    | join("\t")' <<<"$FORGEJO_BODY"
  echo
  jq -r '(.body // "") | gsub("\r"; "")' <<<"$FORGEJO_BODY"
} | forgejo_clean

forgejo_tool_line
