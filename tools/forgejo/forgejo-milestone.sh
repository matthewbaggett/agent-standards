#!/usr/bin/env bash
# List the milestones of the repo, view one, or make a new one.
#
# Answers: which milestones exist, how far each one is, and how do I add one without naming a
# tool? To put an issue in a milestone, see forgejo-issue.sh edit --milestone.
# See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each milestone: id, title, state, open, closed, due. The due date is
#           YYYY-MM-DD, or empty.
#   view    one row: id, title, state, open, closed, due, description. The description fits on
#           one line. Each newline becomes the two characters \n.
#   create  ok
#
# The script lints the title and the description before any tool runs. A finding, or a linter
# that can't run, sends nothing (exit 65 or 69).
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj` is not tried. It has no milestone command. FORGEJO_TOOL=tea|curl
# forces one tool. The script prints `forgejo: tool=<x>` on stderr. A write makes one attempt.
# It never falls back to another tool.
#
# Usage: forgejo-milestone.sh list [--state open|closed|all] [--repo owner/name]
#        forgejo-milestone.sh view <id|title> [--repo owner/name]
#        forgejo-milestone.sh create <title> [--due YYYY-MM-DD] [--desc <text>] [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, the milestone is not found, or the title exists already.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = no usable tool, or the linter can't run.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  list | view | create) ;;
  *) usage ;;
esac

repo=""
state="open"
due=""
desc=""
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --state) [ "$verb" = list ] && [ $# -ge 2 ] || usage; state="$2"; shift 2 ;;
    --due) [ "$verb" = create ] && [ $# -ge 2 ] || usage; due="$2"; shift 2 ;;
    --desc) [ "$verb" = create ] && [ $# -ge 2 ] || usage; desc="$2"; shift 2 ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

case "$verb" in
  list)
    [ "${#pos[@]}" -eq 0 ] || usage
    case "$state" in open | closed | all) ;; *) usage ;; esac
    ;;
  view | create)
    [ "${#pos[@]}" -eq 1 ] && [ -n "${pos[0]}" ] || usage
    ;;
esac
if [ -n "$due" ]; then
  [[ "$due" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "the due date must look like YYYY-MM-DD, got: $due"
  # GNU date takes -d. BSD date takes -j -f. A date that rolls over, such as 02-31, fails the
  # round trip.
  back="$(date -u -d "$due" +%Y-%m-%d 2>/dev/null || date -u -j -f %Y-%m-%d "$due" +%Y-%m-%d 2>/dev/null || true)"
  [ "$back" = "$due" ] || forgejo_die "$FORGEJO_EX_USAGE" "the due date is not a real date: $due"
fi
for text in ${pos[@]+"${pos[@]}"} "$desc"; do
  case "$text" in *$'\n'*) forgejo_die "$FORGEJO_EX_USAGE" "a title or a description must have one line" ;; esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Lint what we send, before any tool runs. No flag or variable turns the lint off. A due date is
# not prose.
if [ "$verb" = create ]; then
  forgejo_lint_title "$tmp" "${pos[0]}"
  [ -z "$desc" ] || forgejo_lint_title "$tmp" "$desc" description
fi

forgejo_resolve_repo "$repo"

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

# all_pages <path>: put every row of a paged list in FORGEJO_BODY, as one JSON array.
all_pages() {
  local page=1 rows="[]" join="?"
  case "$1" in *\?*) join="&" ;; esac
  while [ "$page" -le 20 ]; do
    FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/$1${join}limit=50&page=$page"
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $1"
    [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
    rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
    page=$((page + 1))
  done
  FORGEJO_BODY="$rows"
}

# The columns that list and view share.
row_filter='[
  (.id | tostring),
  ((.title // "") | gsub("[\t\n\r]"; " ")),
  (.state // ""),
  ((.open_issues // 0) | tostring),
  ((.closed_issues // 0) | tostring),
  ((.due_on // "") | .[0:10])
]'

case "$verb" in
  list)
    all_pages "milestones?state=$state"
    jq -r '.[] | '"$row_filter"' | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
  view)
    # A title or a numeric id. A closed milestone counts too.
    all_pages "milestones?state=all"
    found="$(jq -c --arg m "${pos[0]}" '[.[] | select(.title == $m or (.id | tostring) == $m)] | first // empty' <<<"$FORGEJO_BODY")"
    [ -n "$found" ] || forgejo_die "$FORGEJO_EX_FAIL" "no milestone named: ${pos[0]}"
    jq -r "$row_filter"' + [((.description // "") | gsub("\r"; "") | gsub("\n"; "\\n") | gsub("\t"; " "))] | join("\t")' <<<"$found" | forgejo_clean
    ;;
  create)
    # The server accepts a second milestone with the same title. Look first, so a repeat call
    # can't make a twin.
    all_pages "milestones?state=all"
    if jq -e --arg t "${pos[0]}" 'any(.[]; .title == $t)' <<<"$FORGEJO_BODY" >/dev/null; then
      forgejo_die "$FORGEJO_EX_FAIL" "a milestone named ${pos[0]} exists already"
    fi
    jq -n --arg t "${pos[0]}" --arg d "$desc" --arg due "$due" \
      '{title: $t}
       + (if $d != "" then {description: $d} else {} end)
       + (if $due != "" then {due_on: ($due + "T00:00:00Z")} else {} end)' >"$tmp/req.json"
    forgejo_write "$tool" POST "repos/$FORGEJO_REPO/milestones" "$tmp/req.json"
    jq -e 'type == "object" and has("id")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the milestone"
    echo ok
    ;;
esac

forgejo_tool_line "$tool"
