#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-runners.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-runners.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-runners.sh
K1='admin_actions_runners_limit_50_page_1'
K2='admin_actions_runners_limit_50_page_2'

# Ids out of order, one runner with no labels, one idle.
ROWS='[
 {"id":936,"uuid":"e1f0","name":"home","status":"idle","version":"v13.2.0","labels":["home-lan","greynet"]},
 {"id":931,"uuid":"775f","name":"heavy","status":"active","version":"v12.13.2","labels":["heavy"]},
 {"id":940,"uuid":"aaaa","name":"bare","status":"offline","version":"v12.0.0","labels":[]}
]'

setup_basic() {
  ft_fixture "$K1" "$ROWS"
  ft_fixture "$K2" '[]'
}

# --- the tool cases every read script shares ---------------------------------------------------
ft_read_cases setup_basic "$S"

# --- the rows -------------------------------------------------------------------------------------
ft_tools fj tea curl
setup_basic
ft_run "rows" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "one row for each runner" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "sorted by id" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "931 936 940 "
ft_has "heavy row" "$FT_OUT" "$(printf '931\theavy\tactive\theavy\t775f\tv12.13.2')"
ft_has "labels as a comma list" "$FT_OUT" "$(printf '936\thome\tidle\thome-lan,greynet\te1f0\tv13.2.0')"
ft_has "no labels is an empty column" "$FT_OUT" "$(printf '940\tbare\toffline\t\taaaa\tv12.0.0')"
ft_eq "each row has six fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "6 "
ft_lacks "no header" "$FT_OUT" "uuid	version"
ft_has "calls the admin route" "$(cat "$FT_WORK/calls.log")" "REQ GET admin/actions/runners?limit=50&page=1"
ft_eq "no repo route" "$(grep -c 'repos/' "$FT_WORK/calls.log" | tr -d ' ' || true)" 0

# --- label objects, in case a server sends them ------------------------------------------------------------
ft_fixture "$K1" '[{"id":1,"name":"n","status":"active","labels":[{"id":3,"name":"x"},{"id":4,"name":"y"}]}]'
ft_run "label objects" "$S"
ft_has "names joined" "$FT_OUT" "$(printf '1\tn\tactive\tx,y\t\t')"
setup_basic

# --- paging ---------------------------------------------------------------------------------------------------
ft_fixture "$K1" "$(jq -n '[range(0;50) | {id:., name:"r\(.)", status:"idle", labels:[]}]')"
ft_fixture "$K2" "$(jq -n '[range(50;53) | {id:., name:"r\(.)", status:"idle", labels:[]}]')"
ft_fixture 'admin_actions_runners_limit_50_page_3' '[]'
ft_run "paging" "$S"
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53
setup_basic

# --- clean output ---------------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -n --arg esc "$ESC" '[
  {id:1, name:($esc + "[32mgreen" + $esc + "[0m"), status:"a\tb", labels:["x ⁨y⁩ STYLE()", "z\nw"], uuid:"u\rv"}
]')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row despite the tab and newline" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "six fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 6
setup_basic

# --- an empty list --------------------------------------------------------------------------------------------
ft_fixture "$K1" '[]'
ft_run "empty" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- a missing or refused token: exit 77, one line, no rows ------------------------------------------------------
setup_basic
ft_tools fj tea
STUB_TEA_403=1 ft_run "tea, token too weak" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_eq "no stdout" "$FT_OUT" ""
ft_eq "one line on stderr" "$(wc -l <<<"$FT_ERR" | tr -d ' ')" 1
ft_has "names the server's words" "$FT_ERR" "required scope(s): [read:admin]"
ft_has "names the path" "$FT_ERR" "admin/actions/runners"
ft_lacks "no tool line" "$FT_ERR" "tool="
ft_eq "tried only the admin route" "$(grep -c '^REQ' "$FT_WORK/calls.log" | tr -d ' ')" 1
ft_tools curl
STUB_CURL_HTTP=401 ft_run "curl, no login" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_eq "no stdout" "$FT_OUT" ""
ft_eq "one line on stderr" "$(wc -l <<<"$FT_ERR" | tr -d ' ')" 1
ft_has "says a token is required" "$FT_ERR" "token is required"
STUB_CURL_HTTP=403 FORGEJO_TOOL=curl ft_run "forced curl, token too weak" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_tools tea curl
STUB_TEA_403=1 STUB_CURL_HTTP=403 ft_run "both refused" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_eq "one line on stderr" "$(wc -l <<<"$FT_ERR" | tr -d ' ')" 1
STUB_TEA_403=1 FORGEJO_TOOL=tea ft_run "forced tea refused" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_eq "curl not tried" "$(ft_calls curl)" 0
setup_basic
STUB_TEA_403=1 ft_run "tea refused, curl has a login" "$S"
ft_eq "curl takes over, exit 0" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_tools tea
STUB_TEA_403=other ft_run "a 403 about something else" "$S"
ft_eq "exit 1, not 77" "$FT_RC" 1

# --- a server error body -----------------------------------------------------------------------------------------
ft_fixture "$K1" '{"message":"not found","url":"u"}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"not":"a list"}'
ft_run "not a list" "$S"
ft_eq "exit 1" "$FT_RC" 1

# --- usage ----------------------------------------------------------------------------------------------------------
ft_run "an argument" "$S" 1
ft_eq "exit 64" "$FT_RC" 64
ft_run "a flag" "$S" --repo o/r
ft_eq "exit 64" "$FT_RC" 64

ft_summary
