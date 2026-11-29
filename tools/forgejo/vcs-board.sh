#!/usr/bin/env bash
# List the project boards of the repo, read one, put issues on one, or move cards between its
# columns. No browser needed.
#
# Answers: what is on a board, and how do I change it without a logged-in tab? Forgejo has no
# API for boards, so this script calls the web routes with a session cookie from
# vcs-session.sh. A read of a public repo needs no session. A write needs one.
# See docs/Topics/Story-Boards.md for the routes.
#
# Output, tab-separated, no header:
#   list  one row for each board: id, title, url
#   view  one row for each card: column id, column title, issue id, issue number, title. The
#         issue id is the internal id that the routes take. A column with no cards gives no row.
#   add   ok
#   move  ok
#
# The tool is `curl` only. The script prints `forgejo: tool=curl` on stderr. A write makes one
# attempt and never retries.
#
# Usage: vcs-board.sh list [--state open|closed] [--repo owner/name]
#        vcs-board.sh view <board id> [--repo owner/name]
#        vcs-board.sh add <board id> <issue number>... [--repo owner/name]
#        vcs-board.sh move <board id> <column id|column title> <issue number>... [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the board, column, or issue is not found.
# Exit 64 = usage error.
# Exit 69 = no usable tool.
# Exit 77 = a write needs a session, and there is none or the server refused it. Run
#           vcs-session.sh login.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-lib.sh
# shellcheck disable=SC1091
. "$here/vcs-lib.sh"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
case "${1:-}" in list | view | add | move) vcs_deprecated "vcs-board.sh" board "$1" ;; *) vcs_deprecated "vcs-board.sh" board ;; esac

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in list | view | add | move) ;; *) usage ;; esac

repo=""
state="open"
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --state) [ "$verb" = list ] && [ $# -ge 2 ] || usage; state="$2"; shift 2 ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

is_num() { [[ "$1" =~ ^[0-9]+$ ]]; }

case "$verb" in
  list)
    [ "${#pos[@]}" -eq 0 ] || usage
    case "$state" in open | closed) ;; *) usage ;; esac
    ;;
  view)
    { [ "${#pos[@]}" -eq 1 ] && is_num "${pos[0]}"; } || usage
    ;;
  add)
    [ "${#pos[@]}" -ge 2 ] || usage
    for n in "${pos[@]}"; do is_num "$n" || usage; done
    ;;
  move)
    { [ "${#pos[@]}" -ge 3 ] && is_num "${pos[0]}"; } || usage
    for n in "${pos[@]:2}"; do is_num "$n" || usage; done
    ;;
esac

command -v curl >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_NOTOOL" "curl is not installed"
forgejo_resolve_repo "$repo"
base="$(forgejo_url_base)"
jar="${FORGEJO_SESSION_JAR:-$HOME/.config/forgejo/session.$FORGEJO_HOST.jar}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# web <method> <path> [curl args...]: call a web route with the session when there is one. The
# body goes to $tmp/out. The HTTP code goes to WEB_CODE. A call with a cookie sends no Origin
# or Sec-Fetch-Site header, so the cross-origin check passes with no token.
web() {
  local method="$1" path="$2"
  shift 2
  local args=()
  [ ! -s "$jar" ] || args+=(-b "$jar")
  WEB_CODE="$(curl -s -X "$method" ${args[@]+"${args[@]}"} -o "$tmp/out" -w '%{http_code}' "$@" "$base/$FORGEJO_REPO/$path" || true)"
}

need_session() {
  [ -s "$jar" ] || forgejo_die "$FORGEJO_EX_DENIED" "a write needs a session for $FORGEJO_HOST. Run: vcs-session.sh login"
}

# A redirect to the login page, or a 401 or 403, means the session is missing or expired.
check_write() {
  case "$WEB_CODE" in
    200) jq -e '.ok == true' "$tmp/out" >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_FAIL" "the server did not answer ok: $(head -c 200 "$tmp/out" | tr '\n\t' '  ')" ;;
    303 | 401 | 403) forgejo_die "$FORGEJO_EX_DENIED" "the server refused the session (HTTP $WEB_CODE). Run: vcs-session.sh login" ;;
    *) forgejo_die "$FORGEJO_EX_FAIL" "the write failed (HTTP $WEB_CODE)" ;;
  esac
}

# board_rows <board id>: print the card rows of one board. See `view` above.
board_rows() {
  web GET "projects/$1"
  case "$WEB_CODE" in
    200) ;;
    404) forgejo_die "$FORGEJO_EX_FAIL" "board $1 is not found in $FORGEJO_REPO" ;;
    *) forgejo_die "$FORGEJO_EX_FAIL" "the board page failed (HTTP $WEB_CODE)" ;;
  esac
  # One state machine over the page: a column opens, its title follows, then each card gives
  # its internal id, and its title link gives the number and title.
  perl -e '
    sub clean { my $s = shift; $s =~ s/&#39;|&#x27;/\x27/g; $s =~ s/&quot;/"/g; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&amp;/&/g; $s =~ s/[\t\n\r]/ /g; $s }
    my ($col, $ctitle, $iid);
    while (<>) {
      if (/class="project-column"[^>]*data-id="(\d+)"/) { $col = $1; $ctitle = ""; $iid = ""; next }
      if (defined $col && !length $ctitle && /project-column-title-label">([^<]*)</) { $ctitle = clean($1); next }
      if (/class="issue-card[^"]*"[^>]*data-issue="(\d+)"/) { $iid = $1; next }
      if (length($iid // "") && /class="issue-card-title[^"]*"[^>]*href="[^"]*\/(?:issues|pulls)\/(\d+)">([^<]*)</) {
        print join("\t", $col, $ctitle, $iid, $1, clean($2)), "\n"; $iid = "";
      }
    }' "$tmp/out"
}

# issue_id <number>: print the internal id of an issue.
issue_id() {
  local id
  FORGEJO_TOOL=curl forgejo_api "repos/$FORGEJO_REPO/issues/$1"
  id="$(jq -r '.id // empty' <<<"$FORGEJO_BODY")"
  [ -n "$id" ] || forgejo_die "$FORGEJO_EX_FAIL" "issue $1 is not found in $FORGEJO_REPO"
  printf '%s' "$id"
}

case "$verb" in
  list)
    page=1
    : >"$tmp/boards"
    while [ "$page" -le 10 ]; do
      web GET "projects?state=$state&page=$page"
      [ "$WEB_CODE" = 200 ] || forgejo_die "$FORGEJO_EX_FAIL" "the board list failed (HTTP $WEB_CODE)"
      perl -e '
        my $repo = shift;
        while (<>) {
          if (/<a class="muted tw-break-anywhere" href="\/\Q$repo\E\/projects\/(\d+)">([^<]*)<\/a>/) {
            my ($id, $t) = ($1, $2);
            $t =~ s/&#39;|&#x27;/\x27/g; $t =~ s/&quot;/"/g; $t =~ s/&lt;/</g; $t =~ s/&gt;/>/g; $t =~ s/&amp;/&/g; $t =~ s/[\t\n\r]/ /g;
            print join("\t", $id, $t, "/$repo/projects/$id"), "\n";
          }
        }' "$FORGEJO_REPO" "$tmp/out" >"$tmp/page"
      # A page past the last one repeats the last page, so stop when nothing is new.
      new="$(grep -vxFf "$tmp/boards" "$tmp/page" || true)"
      [ -n "$new" ] || break
      printf '%s\n' "$new" >>"$tmp/boards"
      page=$((page + 1))
    done
    while IFS=$'\t' read -r id title path; do
      printf '%s\t%s\t%s%s\n' "$id" "$(forgejo_clean <<<"$title")" "$base" "$path"
    done <"$tmp/boards"
    ;;
  view)
    board_rows "${pos[0]}" >"$tmp/rows"
    forgejo_clean <"$tmp/rows"
    ;;
  add)
    need_session
    ids=""
    for n in "${pos[@]:1}"; do
      ids="${ids:+$ids,}$(issue_id "$n")"
    done
    web POST "issues/projects" --data-urlencode "id=${pos[0]}" --data-urlencode "issue_ids=$ids"
    check_write
    echo ok
    ;;
  move)
    need_session
    board="${pos[0]}"
    target="${pos[1]}"
    board_rows "$board" >"$tmp/rows"
    if is_num "$target" && cut -f1 "$tmp/rows" | grep -qx "$target"; then
      col="$target"
    else
      col="$(awk -F'\t' -v t="$(tr '[:upper:]' '[:lower:]' <<<"$target")" 'tolower($2) == t { print $1; exit }' "$tmp/rows")"
    fi
    # A column with no cards has no row. Read its id from the page then.
    if [ -z "$col" ]; then
      col="$(perl -e 'my $t = lc shift; my $c; while (<>) { $c = $1 if /class="project-column"[^>]*data-id="(\d+)"/; if (/project-column-title-label">([^<]*)</ && lc($1) eq $t) { print $c; exit } }' "$target" "$tmp/out")"
    fi
    [ -n "$col" ] || forgejo_die "$FORGEJO_EX_FAIL" "column $target is not found on board $board"
    : >"$tmp/moving"
    for n in "${pos[@]:2}"; do
      id="$(issue_id "$n")"
      printf '%s\n' "$id" >>"$tmp/moving"
    done
    # The body lists the whole column in order. Keep the cards there, then add the moved ones.
    {
      awk -F'\t' -v c="$col" '$1 == c { print $3 }' "$tmp/rows" | grep -vxFf "$tmp/moving" || true
      cat "$tmp/moving"
    } | jq -Rsc '[split("\n")[] | select(length > 0) | tonumber] | {issues: [to_entries[] | {issueID: .value, sorting: .key}]}' >"$tmp/body"
    web POST "projects/$board/$col/move" -H 'Content-Type: application/json' --data-binary "@$tmp/body"
    check_write
    echo ok
    ;;
esac
forgejo_tool_line curl
