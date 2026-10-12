#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-board.sh. Replaces `curl` on PATH with a stub that serves
# board pages and API lookups. See forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-board.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-board.sh

ft_tools
for t in awk cut cp; do ln -sf "$(command -v "$t")" "$FT_WORK/bin/$t"; done

# The stub. A web route answers from $FT_WORK/web/<METHOD>_<path with / as _>. The body goes to
# the -o file, and -w prints the HTTP code from the first line of $FT_WORK/web/<key>.code (200
# when there is none). An API call answers from $FT_WORK/fix like the stock stub.
mkdir -p "$FT_WORK/web"
cat >"$FT_WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
method=GET out="" wfmt="" url="" cookie=0 data=""
args=("$@")
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -o) out="$2"; shift 2 ;;
    -w) wfmt="$2"; shift 2 ;;
    -b) cookie=1; shift 2 ;;
    --data-binary) data="${2#@}"; [ ! -f "$data" ] || data="$(cat "$data")"; shift 2 ;;
    --data-urlencode) data="$data$2&"; shift 2 ;;
    --data) data="$(cat "${2#@}")"; shift 2 ;;
    -H) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
echo "curl cookie=$cookie $method $url $data" >>"$FT_WORK/calls.log"
path="${url#https://*/}"
case "$url" in
  */api/v1/*)
    key="$(printf '%s' "${url#*/api/v1/}" | sed -E 's#[^A-Za-z0-9]+#_#g')"
    [ -f "$FT_WORK/fix/$key.json" ] || exit 22
    cat "$FT_WORK/fix/$key.json"
    exit 0 ;;
esac
key="${method}_$(printf '%s' "$path" | sed -E 's#[^A-Za-z0-9]+#_#g')"
code=200
[ ! -f "$FT_WORK/web/$key.code" ] || code="$(cat "$FT_WORK/web/$key.code")"
if [ -f "$FT_WORK/web/$key" ]; then cp "$FT_WORK/web/$key" "$out"; else : >"$out"; fi
[ -z "$wfmt" ] || printf '%s' "${wfmt//%\{http_code\}/$code}"
STUB
chmod +x "$FT_WORK/bin/curl"

web() { printf '%s' "$2" >"$FT_WORK/web/$1"; }
code() { printf '%s' "$2" >"$FT_WORK/web/$1.code"; }
log() { cat "$FT_WORK/calls.log"; }

card() { # card <internal id> <number> <title>
  printf '<div class="issue-card tw-break-anywhere " data-issue="%s">\n<div class="issue-card-icon"></div>\n<a class="issue-card-title muted issue-title tw-break-anywhere" href="/o/r/issues/%s">%s</a>\n</div>\n' "$1" "$2" "$3"
}
column() { # column <id> <title> <cards...>
  printf '<div class="project-column" data-id="%s" data-sorting="0" data-url="/o/r/projects/1/%s">\n<span class="project-column-title-label">%s</span>\n' "$1" "$1" "$2"
  shift 2
  printf '%s' "$@"
  printf '</div>\n'
}

web GET_o_r_projects_1 "$(column 90 Backlog "$(card 3876 165 "Retool &amp; it's &#39;done&#39;")" "$(card 3877 166 "Tab	here")")$(column 91 "To Do" "$(card 4001 200 Next)")$(column 92 Done)"
code GET_o_r_projects_9 404
web GET_o_r_projects_state_open_page_1 '<a class="muted tw-break-anywhere" href="/o/r/projects/1">Story &amp; one</a>
<a class="muted tw-break-anywhere" href="/o/r/projects/2">Two</a>'
# Page 2 repeats page 1, as the server does past the last page.
cp "$FT_WORK/web/GET_o_r_projects_state_open_page_1" "$FT_WORK/web/GET_o_r_projects_state_open_page_2"
ft_fixture 'repos_o_r_issues_165' '{"id":3876,"number":165}'
ft_fixture 'repos_o_r_issues_166' '{"id":3877,"number":166}'
ft_fixture 'repos_o_r_issues_200' '{"id":4001,"number":200}'
ft_fixture 'repos_o_r_issues_300' '{"id":4300,"number":300}'

# A jar for the write cases. The read cases run with no jar.
JAR="$FT_WORK/jar"
export FORGEJO_SESSION_JAR="$FT_WORK/nojar"

# === list =====================================================================
ft_run "list" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_eq "rows, repeat page dropped" "$FT_OUT" "$(printf '1\tStory & one\thttps://git.grey.ooo/o/r/projects/1\n2\tTwo\thttps://git.grey.ooo/o/r/projects/2')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_lacks "no cookie with no jar" "$(log)" "cookie=1"
ft_run "list, bad state" "$S" list --state all
ft_eq "usage" "$FT_RC" 64

# === view =====================================================================
ft_run "view" "$S" view 1
ft_eq "exit" "$FT_RC" 0
ft_eq "three card rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "first row, entities decoded" "$(sed -n 1p <<<"$FT_OUT")" "$(printf "90\tBacklog\t3876\t165\tRetool & it's 'done'")"
ft_eq "second row, tab is a space" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '90\tBacklog\t3877\t166\tTab here')"
ft_eq "third row, other column" "$(sed -n 3p <<<"$FT_OUT")" "$(printf '91\tTo Do\t4001\t200\tNext')"
ft_run "view, unknown board" "$S" view 9
ft_eq "exit 1" "$FT_RC" 1
ft_run "view, no id" "$S" view
ft_eq "usage" "$FT_RC" 64

# === writes need a session ====================================================
ft_run "add, no session" "$S" add 1 165
ft_eq "exit 77" "$FT_RC" 77
ft_has "names the fix" "$FT_ERR" "forgejo-session.sh login"
ft_lacks "no request sent" "$(log)" "POST"

printf 'x' >"$JAR"
export FORGEJO_SESSION_JAR="$JAR"

# === add ======================================================================
web POST_o_r_issues_projects '{"ok":true}'
ft_run "add two issues" "$S" add 1 165 166
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "internal ids, in order" "$(log)" "issue_ids=3876,3877&"
ft_has "board id" "$(log)" "id=1&"
ft_has "cookie sent" "$(log)" "cookie=1 POST"
ft_run "add, unknown issue" "$S" add 1 999
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no POST" "$(log)" "POST"
code POST_o_r_issues_projects 303
ft_run "add, expired session" "$S" add 1 165
ft_eq "exit 77" "$FT_RC" 77
code POST_o_r_issues_projects 200
web POST_o_r_issues_projects '{"ok":false}'
ft_run "add, server says not ok" "$S" add 1 165
ft_eq "exit 1" "$FT_RC" 1
web POST_o_r_issues_projects '{"ok":true}'

# === move =====================================================================
web POST_o_r_projects_1_91_move '{"ok":true}'
ft_run "move by column title, case blind" "$S" move 1 "to do" 165
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "keeps the card already there, then adds the new one" "$(log)" '{"issues":[{"issueID":4001,"sorting":0},{"issueID":3876,"sorting":1}]}'
ft_run "move by column id" "$S" move 1 91 166 165
ft_has "two cards appended in the order given" "$(log)" '{"issues":[{"issueID":4001,"sorting":0},{"issueID":3877,"sorting":1},{"issueID":3876,"sorting":2}]}'
web POST_o_r_projects_1_92_move '{"ok":true}'
ft_run "move into an empty column" "$S" move 1 Done 165
ft_eq "exit" "$FT_RC" 0
ft_has "only the moved card" "$(log)" '{"issues":[{"issueID":3876,"sorting":0}]}'
ft_run "move a card already in the column" "$S" move 1 "To Do" 200
ft_has "it is not listed twice" "$(log)" '{"issues":[{"issueID":4001,"sorting":0}]}'
ft_run "move, unknown column" "$S" move 1 Nowhere 165
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no POST" "$(log)" "POST"
ft_run "move, too few arguments" "$S" move 1 "To Do"
ft_eq "usage" "$FT_RC" 64
ft_run "move, issue is not a number" "$S" move 1 "To Do" abc
ft_eq "usage" "$FT_RC" 64

ft_summary
