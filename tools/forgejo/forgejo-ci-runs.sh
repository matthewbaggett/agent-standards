#!/usr/bin/env bash
# List CI runs, one line for each, newest first.
#
# Answers: which runs did CI make, and how did each one end? See docs/Topics/Forgejo-Scripts.md.
# Take a run-id from the first column to list its jobs with forgejo-ci-jobs.sh.
#
# Output, tab-separated, no header: run-id, index, status, branch, head-sha, title, url.
#   run-id    the global id. forgejo-ci-jobs.sh takes this one.
#   index     the number in the web address and in the list on the site, such as 1148.
#   status    success, failure, running, waiting, cancelled, and so on, as Forgejo gives it. The
#             server leaves `conclusion` null, so status holds the outcome.
#   branch    the ref of the run. A push run holds the branch name, such as main. A pull request
#             run holds `#<n>`, such as #222. The server gives no branch name for a pull request.
#   head-sha  the commit the run tested.
# --branch keeps the runs whose branch column equals the value. --sha keeps the runs of one
# commit. --status keeps one status. --limit keeps the newest <n> rows. The default is 20.
# --limit 0 reads every run, up to 1000.
#
# The script filters on its own side, and reads 50 runs a page until it holds enough rows. On this
# Forgejo a request with no `page` ignores `limit` and returns every run: 16 MB and 10 seconds. A
# request with `page` honours `limit`. So the script always sends `page`. The `branch` filter of
# the server does nothing. A full 40-character --sha adds a server filter, which does work.
#
# Tools: `fj actions` has no run list, and `tea actions runs view` breaks on this server. So the
# order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-ci-runs.sh [--branch <name|#n>] [--sha <sha>] [--status <status>] [--limit <n>] [--repo owner/name]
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

branch=""
sha=""
status=""
limit=20
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --branch) [ $# -ge 2 ] || usage; branch="$2"; shift 2 ;;
    --sha) [ $# -ge 2 ] || usage; sha="$2"; shift 2 ;;
    --status) [ $# -ge 2 ] || usage; status="$2"; shift 2 ;;
    --limit) [ $# -ge 2 ] || usage; limit="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[[ "$limit" =~ ^[0-9]+$ ]] || usage
[ -z "$sha" ] || [[ "$sha" =~ ^[0-9A-Fa-f]{4,64}$ ]] || usage

forgejo_resolve_repo "$repo"

# The filter on this side. The server ignores some of these. These are jq variables, not shell.
# shellcheck disable=SC2016
keep='map(select(
      ($branch == "" or (.prettyref // "") == $branch)
      and ($sha == "" or ((.commit_sha // "") | startswith($sha)))
      and ($status == "" or (.status // "") == $status)))'

path="repos/$FORGEJO_REPO/actions/runs"
# The server filter needs the full sha. A short one filters on this side only.
extra=""
[ "${#sha}" -ne 40 ] || extra="&head_sha=$sha"

# Read a page at a time, always with `page`, until the filtered rows reach the limit.
rows="[]"
prev=""
page=1
while [ "$page" -le 20 ]; do
  forgejo_api "$path?page=$page&limit=50$extra"
  jq -e 'type == "object" and (.workflow_runs | type == "array")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a run list"
  [ "$(jq '.workflow_runs | length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
  [ "$FORGEJO_BODY" != "$prev" ] || break
  prev="$FORGEJO_BODY"
  rows="$(jq -s '.[0] + (.[1].workflow_runs)' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
  if [ "$limit" -gt 0 ]; then
    have="$(jq --arg branch "$branch" --arg sha "$sha" --arg status "$status" "$keep | length" <<<"$rows")"
    [ "$have" -lt "$limit" ] || break
  fi
  page=$((page + 1))
done

jq -r --arg branch "$branch" --arg sha "$sha" --arg status "$status" --argjson limit "$limit" "
  sort_by(.id) | reverse
  | $keep"'
  | (if $limit > 0 then .[0:$limit] else . end)
  | .[]
  | [ (.id | tostring),
      ((.index_in_repo // "") | tostring),
      (.status // ""),
      (.prettyref // ""),
      (.commit_sha // ""),
      (.title // ""),
      (.html_url // "") ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$rows" | forgejo_clean

forgejo_tool_line
