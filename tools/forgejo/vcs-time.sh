#!/usr/bin/env bash
# Log time on an issue, list the time entries, or total them.
#
# Answers: how do I log minutes on an issue, see what is logged, and add it up, without naming a
# tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   add     ok, the new total of the issue in seconds, and that total as h-m-s
#   list    one row for each entry: time-id, user, seconds, created, issue. The issue is its
#           number.
#   total   one row: seconds, h-m-s. For example `5100  1h25m0s`, tab-separated.
#
# A duration is hours, minutes, and seconds, each optional, in that order. For example 1h25m,
# 90m, 45s, or 2h5m30s. The h-m-s text always has all three parts.
#
# `list` and `total` take an issue number, or none for the whole repo. --mine keeps only the
# entries of the logged-in user.
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj` is not tried. It has no time tracking. FORGEJO_TOOL=tea|curl
# forces one tool. The script prints `forgejo: tool=<x>` on stderr. A write makes one attempt.
# It never falls back to another tool, because a retry could log the time twice.
#
# Usage: forgejo-time.sh add <n> <duration> [--repo owner/name]
#        forgejo-time.sh list [<n>] [--mine] [--repo owner/name]
#        forgejo-time.sh total [<n>] [--mine] [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the issue is not found.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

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
  add | list | total) ;;
  *) usage ;;
esac

repo=""
mine=0
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --mine) [ "$verb" != add ] || usage; mine=1; shift ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

n=""
seconds=0
case "$verb" in
  add)
    [ "${#pos[@]}" -eq 2 ] && [[ "${pos[0]}" =~ ^[0-9]+$ ]] || usage
    n="${pos[0]}"
    [[ "${pos[1]}" =~ ^([0-9]+h)?([0-9]+m)?([0-9]+s)?$ ]] && [ -n "${pos[1]}" ] || usage
    [[ "${pos[1]}" =~ ^(([0-9]+)h)?(([0-9]+)m)?(([0-9]+)s)?$ ]]
    seconds=$((10#${BASH_REMATCH[2]:-0} * 3600 + 10#${BASH_REMATCH[4]:-0} * 60 + 10#${BASH_REMATCH[6]:-0}))
    [ "$seconds" -gt 0 ] || forgejo_die "$FORGEJO_EX_USAGE" "the duration must be more than zero: ${pos[1]}"
    ;;
  list | total)
    [ "${#pos[@]}" -le 1 ] || usage
    if [ "${#pos[@]}" -eq 1 ]; then
      [[ "${pos[0]}" =~ ^[0-9]+$ ]] || usage
      n="${pos[0]}"
    fi
    ;;
esac

forgejo_resolve_repo "$repo"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

# all_pages <path>: put every row of a paged list in FORGEJO_BODY, as one JSON array. A server
# that ignores `page` would send the same rows again. The loop stops when a page repeats the
# first id of page one.
all_pages() {
  local page=1 rows="[]" join="?" first="" head_id
  case "$1" in *\?*) join="&" ;; esac
  while [ "$page" -le 20 ]; do
    FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/$1${join}limit=50&page=$page"
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $1"
    [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
    head_id="$(jq -r '.[0].id' <<<"$FORGEJO_BODY")"
    [ "$head_id" != "$first" ] || break
    [ -n "$first" ] || first="$head_id"
    rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
    page=$((page + 1))
  done
  FORGEJO_BODY="$rows"
}

# hms <seconds>: print 1h25m0s.
hms() {
  printf '%dh%dm%ds' $(($1 / 3600)) $(($1 % 3600 / 60)) $(($1 % 60))
}

# load_entries: put the wanted entries in FORGEJO_BODY. --mine keeps the entries of the login.
load_entries() {
  if [ -n "$n" ]; then
    all_pages "issues/$n/times"
  else
    all_pages "times"
  fi
  if [ "$mine" -eq 1 ]; then
    local me entries="$FORGEJO_BODY"
    FORGEJO_TOOL="$tool" forgejo_api "user"
    me="$(jq -r '.login // empty' <<<"$FORGEJO_BODY")"
    [ -n "$me" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server did not name the logged-in user. --mine needs a login"
    FORGEJO_BODY="$(jq -c --arg me "$me" '[.[] | select(.user_name == $me)]' <<<"$entries")"
  fi
}

# sum_entries <json>: the sum of the seconds of the entries.
sum_entries() {
  jq '[.[].time] | add // 0' <<<"$1"
}

case "$verb" in
  add)
    jq -n --argjson t "$seconds" '{time: $t}' >"$tmp/req.json"
    forgejo_write "$tool" POST "repos/$FORGEJO_REPO/issues/$n/times" "$tmp/req.json"
    jq -e 'type == "object" and has("id")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the time entry"
    # The write is done. A failed read of the new total must not look like a failed write.
    if after="$(forgejo_api_call "$tool" "repos/$FORGEJO_REPO/issues/$n/times" 2>/dev/null)" \
      && jq -e 'type == "array"' <<<"$after" >/dev/null 2>&1; then
      total="$(sum_entries "$after")"
      printf 'ok\t%s\t%s\n' "$total" "$(hms "$total")"
    else
      echo "forgejo: the time is logged, but the new total could not be read" >&2
      echo ok
    fi
    ;;
  list)
    load_entries
    jq -r '.[] | [
        (.id | tostring),
        ((.user_name // "") | gsub("[\t\n\r]"; " ")),
        (.time | tostring),
        (.created // ""),
        ((.issue.number // "") | tostring)
      ] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
  total)
    load_entries
    total="$(sum_entries "$FORGEJO_BODY")"
    printf '%s\t%s\n' "$total" "$(hms "$total")"
    ;;
esac

forgejo_tool_line "$tool"
