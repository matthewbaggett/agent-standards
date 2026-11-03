#!/usr/bin/env bash
# Print the state of one pull request on one line: is it open, a draft, mergeable, and green?
#
# Answers: can this pull request merge, and if not, why? See docs/Topics/Forgejo-Scripts.md.
#
# Output, one row, tab-separated, no header:
#   state            open, closed, or merged.
#   draft            true or false.
#   mergeable        true or false, as Forgejo reports it. One field has three causes: a draft, a
#                    conflict, or a missing review. Read draft and conflicted_files next to it.
#   conflicted_files the conflicting paths, comma-separated. Empty when the server gives none.
#                    This Forgejo gives null for a real conflict too, so empty does not prove the
#                    merge is clean. Test the merge with git when it matters.
#   ci               failure, pending, warning, success, or none. The worst newest status of the
#                    head commit wins. See forgejo_ci_summary in forgejo-lib.sh.
#   head-sha         the full sha of the head commit.
#   url              the web address of the pull request.
#   pushed           with --pushed only: an eighth and last column. The commit time of the head
#                    commit, in UTC, such as 2026-10-17T10:00:00Z. A comment or a label change
#                    never moves it, so it measures idle time. It costs one more request.
#
# Tools: `fj pr status` prints no head sha and no mergeable field, and `fj` has no raw API. So the
# order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-pr-status.sh <n> [--pushed] [--repo owner/name]
# Exit 0  = printed the row.
# Exit 1  = the call failed, or the pull request is not found.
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
want_pushed=0
while [ $# -gt 0 ]; do
  case "$1" in
    --pushed) want_pushed=1; shift ;;
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$n" ] || usage; n="$1"; shift ;;
  esac
done
[[ "$n" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api "repos/$FORGEJO_REPO/pulls/$n"
jq -e 'type == "object" and has("number") and (.head | type == "object")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
  || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return pull request $n"
pr="$FORGEJO_BODY"
sha="$(jq -r '.head.sha // ""' <<<"$pr")"
[ -n "$sha" ] || forgejo_die "$FORGEJO_EX_FAIL" "pull request $n has no head sha"

# The statuses use the same tool order. A forced tool stays forced.
forgejo_ci_summary "$sha"

# The commit time of the head commit. An empty column means the server gave no date.
pushed=""
if [ "$want_pushed" -eq 1 ]; then
  forgejo_api "repos/$FORGEJO_REPO/git/commits/$sha"
  pushed="$(jq -r '.commit.committer.date // .created // ""' <<<"$FORGEJO_BODY")"
fi

jq -r --arg ci "$FORGEJO_CI" --arg pushed "$pushed" --argjson want_pushed "$want_pushed" '
  [ (if .merged == true then "merged" else (.state // "") end),
    ((.draft // false) | tostring),
    ((.mergeable // false) | tostring),
    ((.conflicted_files // []) | join(",")),
    $ci,
    (.head.sha // ""),
    (.html_url // "") ]
  + (if $want_pushed == 1 then [$pushed] else [] end)
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$pr" | forgejo_clean

forgejo_tool_line
