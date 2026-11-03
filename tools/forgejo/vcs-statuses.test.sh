#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-statuses.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-statuses.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-statuses.sh
K1='repos_o_r_commits_abc123_statuses_limit_50_page_1'
K2='repos_o_r_commits_abc123_statuses_limit_50_page_2'
K3='repos_o_r_commits_abc123_statuses_limit_50_page_3'

# Two contexts. "lint" ran twice: the older run failed, the newer run passed.
ROWS='[
 {"id":12,"status":"success","target_url":"/o/r/actions/runs/9/jobs/1","context":"lint"},
 {"id":11,"status":"pending","target_url":"/o/r/actions/runs/9/jobs/0","context":"build"},
 {"id":7,"status":"failure","target_url":"https://ci.example/old","context":"lint"}
]'

setup_basic() {
  ft_fixture "$K1" "$ROWS"
  ft_fixture "$K2" '[]'
}

# --- the order: tea first --------------------------------------------------
ft_tools fj tea curl
setup_basic
ft_run "tea answers first" "$S" abc123
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "stdout row count" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_has "row 1" "$FT_OUT" "$(printf 'lint\tsuccess\thttps://git.grey.ooo/o/r/actions/runs/9/jobs/1')"
ft_has "absolute url kept" "$FT_OUT" "$(printf 'lint\tfailure\thttps://ci.example/old')"
ft_lacks "no header" "$FT_OUT" "context"
ft_eq "fj not called, it can't read statuses" "$(ft_calls fj)" 0
ft_eq "curl not called" "$(ft_calls curl)" 0

# --- fj alone is not enough ------------------------------------------------
ft_tools fj
ft_run "only fj" "$S" abc123
ft_eq "exit 69 with only fj" "$FT_RC" 69
ft_eq "no stdout" "$FT_OUT" ""

# --- fall back to curl when tea is missing ----------------------------------
ft_tools fj curl
setup_basic
ft_run "no tea" "$S" abc123
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_eq "row count" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_has "curl sends the netrc" "$(cat "$FT_WORK/calls.log")" "--netrc"
ft_has "curl url" "$(cat "$FT_WORK/calls.log")" "https://git.grey.ooo/api/v1/repos/o/r/commits/abc123/statuses?limit=50&page=1"

# --- fall back to curl when tea has no login or fails ------------------------
ft_tools tea curl
setup_basic
STUB_TEA_LOGIN=none ft_run "tea has no login" "$S" abc123
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
STUB_TEA_FAIL=1 ft_run "tea call fails" "$S" abc123
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"

# --- FORGEJO_TOOL forces one tool -------------------------------------------
ft_tools fj tea curl
setup_basic
FORGEJO_TOOL=curl ft_run "force curl" "$S" abc123
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_eq "tea not asked for data" "$(grep -c '^tea api' "$FT_WORK/calls.log" | tr -d ' ' || true)" 0
FORGEJO_TOOL=tea ft_run "force tea" "$S" abc123
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
FORGEJO_TOOL=fj ft_run "force fj" "$S" abc123
ft_eq "exit 69" "$FT_RC" 69
ft_has "says why" "$FT_ERR" "fj cannot make this call"
FORGEJO_TOOL=bogus ft_run "force bogus" "$S" abc123
ft_eq "exit 64" "$FT_RC" 64
STUB_TEA_FAIL=1 FORGEJO_TOOL=tea ft_run "forced tea fails" "$S" abc123
ft_eq "a forced tool does not fall back" "$FT_RC" 1
ft_lacks "no tool line on failure" "$FT_ERR" "tool=curl"

# --- no tool at all ------------------------------------------------------------
ft_tools
ft_run "no tools" "$S" abc123
ft_eq "exit 69" "$FT_RC" 69

# --- --latest -------------------------------------------------------------------
ft_tools tea
setup_basic
ft_run "latest" "$S" abc123 --latest
ft_eq "one row for each context" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_has "kept the newer lint row" "$FT_OUT" "$(printf 'lint\tsuccess')"
ft_lacks "dropped the older lint row" "$FT_OUT" "failure"
ft_has "build row" "$FT_OUT" "$(printf 'build\tpending')"

# --- --description ----------------------------------------------------------------
ft_fixture "$K1" '[
 {"id":3,"status":"success","target_url":"","context":"lint","description":"Successful in 41s"},
 {"id":2,"status":"failure","target_url":"","context":"multi","description":"line one\nline\ttwo\r\nline three"},
 {"id":1,"status":"pending","target_url":"","context":"none"}
]'
ft_fixture "$K2" '[]'
ft_run "description flag" "$S" abc123 --description
ft_eq "exit" "$FT_RC" 0
ft_eq "one line for each row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_has "description is the last column" "$FT_OUT" "$(printf 'lint\tsuccess\t\tSuccessful in 41s')"
ft_has "tab and newline flattened" "$FT_OUT" "$(printf 'multi\tfailure\t\tline one line two  line three')"
ft_has "missing description is an empty column" "$FT_OUT" "$(printf 'none\tpending\t\t')"
ft_eq "each row has four fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "4 "
ft_run "flag off" "$S" abc123
ft_eq "flag off keeps three fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "3 "
ft_lacks "flag off prints no description" "$FT_OUT" "Successful"
ft_run "flag with latest" "$S" abc123 --latest --description
ft_eq "latest and description exit" "$FT_RC" 0
ft_eq "latest and description rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- paging ------------------------------------------------------------------------
ft_fixture "$K1" "$(jq -n '[range(0;50) | {id:(1000-.), status:"success", target_url:"/o/r/actions/runs/1/jobs/\(.)", context:"job-\(.)"}]')"
ft_fixture "$K2" "$(jq -n '[range(50;53) | {id:(1000-.), status:"success", target_url:"", context:"job-\(.)"}]')"
ft_fixture "$K3" '[]'
ft_run "paging" "$S" abc123
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53

# --- clean output --------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K2" '[]'
ft_fixture "$K1" "$(jq -n --arg esc "$ESC" '[
  {id:1, status:"success", target_url:"/o/r/x", context:($esc + "[32mgreen" + $esc + "[0m"),
   description:"x"},
  {id:2, status:"failure", target_url:"", context:"bidi ⁨name⁩ STYLE() tab\there\nnewline\rcr"}
]')"
ft_run "clean" "$S" abc123
ft_clean_output "clean"
ft_eq "two rows despite the tab and newline" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_has "colour code gone" "$FT_OUT" "green"
ft_eq "each row has three fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "3 "

# --- an empty list ---------------------------------------------------------------------
ft_fixture "$K1" '[]'
ft_run "empty" "$S" abc123
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- a server error body -----------------------------------------------------------------
ft_fixture "$K1" '{"message":"not found"}'
ft_run "error body" "$S" abc123
ft_eq "exit 1" "$FT_RC" 1

# --- --repo -------------------------------------------------------------------------------
ft_fixture 'repos_x_y_commits_abc123_statuses_limit_50_page_1' "$ROWS"
ft_fixture 'repos_x_y_commits_abc123_statuses_limit_50_page_2' '[]'
ft_run "--repo" "$S" abc123 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- usage ---------------------------------------------------------------------------------
ft_run "no sha" "$S"
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad flag" "$S" abc123 --nope
ft_eq "exit 64" "$FT_RC" 64
ft_run "two shas" "$S" abc123 def456
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad sha" "$S" 'a b'
ft_eq "exit 64" "$FT_RC" 64

ft_summary
