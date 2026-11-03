#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-protection.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-protection.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-protection.sh
K1='repos_o_r_branch_protections_limit_50_page_1'
K2='repos_o_r_branch_protections_limit_50_page_2'

# Three rules: `main` with checks and a push whitelist, a release pattern with approvals and open
# push, and a rule that turns status checks off but keeps a stale context list.
ROWS='[
 {"branch_name":"main","rule_name":"main","enable_push":true,"enable_push_whitelist":true,
  "enable_status_check":true,"status_check_contexts":["CI / * (pull_request)","Lint tracker prose / * (pull_request_target)"],
  "required_approvals":1,"apply_to_admins":true},
 {"branch_name":"","rule_name":"release/*","enable_push":true,"enable_push_whitelist":false,
  "enable_status_check":true,"status_check_contexts":["CI / build"],"required_approvals":2,"apply_to_admins":false},
 {"rule_name":"old","enable_push":false,"enable_status_check":false,"status_check_contexts":["stale"],
  "required_approvals":0}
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
ft_run "all rules" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "one row for each rule" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_has "main row" "$FT_OUT" "$(printf 'main\tCI / * (pull_request),Lint tracker prose / * (pull_request_target)\t1\twhitelist\tyes')"
ft_has "pattern row, open push" "$FT_OUT" "$(printf 'release/*\tCI / build\t2\tall\tno')"
ft_has "checks off hides the stale list, no push, no admins key" "$FT_OUT" "$(printf 'old\t\t0\tnone\tno')"
ft_eq "each row has five fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "5 "
ft_lacks "no header" "$FT_OUT" "required-contexts"
ft_has "calls the list route" "$(cat "$FT_WORK/calls.log")" "REQ GET repos/o/r/branch_protections?limit=50&page=1"

# --- a branch filter ---------------------------------------------------------------------------------
ft_run "branch main" "$S" main
ft_eq "exit" "$FT_RC" 0
ft_eq "only the main rule" "$(cut -f1 <<<"$FT_OUT")" "main"
ft_run "branch matches a pattern" "$S" release/1.2
ft_eq "the pattern rule covers it" "$(cut -f1 <<<"$FT_OUT")" "release/*"
ft_run "a star stops at a slash" "$S" release/1/2
ft_eq "no rule covers it" "$FT_OUT" ""
ft_eq "no rule is exit 0" "$FT_RC" 0
ft_has "tool line still prints" "$FT_ERR" "forgejo: tool=tea"
ft_run "no rule for the branch" "$S" feature/x
ft_eq "no rows" "$FT_OUT" ""
ft_eq "exit 0" "$FT_RC" 0
ft_fixture "$K1" '[{"rule_name":"feat/**","enable_status_check":false,"required_approvals":0},{"rule_name":"a.b","required_approvals":0}]'
ft_run "double star crosses slashes" "$S" feat/x/y
ft_eq "the ** rule covers it" "$(cut -f1 <<<"$FT_OUT")" "feat/**"
ft_run "a dot is a dot" "$S" aXb
ft_eq "a.b does not cover aXb" "$FT_OUT" ""
setup_basic

# --- paging --------------------------------------------------------------------------------------------
ft_fixture "$K1" "$(jq -n '[range(0;50) | {rule_name:"r\(.)", required_approvals:0}]')"
ft_fixture "$K2" "$(jq -n '[range(50;53) | {rule_name:"r\(.)", required_approvals:0}]')"
ft_fixture 'repos_o_r_branch_protections_limit_50_page_3' '[]'
ft_run "paging" "$S"
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53
setup_basic

# --- clean output ----------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -n --arg esc "$ESC" '[
  {rule_name:($esc + "[32mgreen" + $esc + "[0m"), required_approvals:1, enable_status_check:true,
   status_check_contexts:["a\tb ⁨c⁩ STYLE() d\ne\rf"]}
]')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row despite the tab and newline" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "five fields" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 5
setup_basic

# --- an empty list ------------------------------------------------------------------------------------------
ft_fixture "$K1" '[]'
ft_run "empty" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""

# --- a refused token: exit 77, one line, no rows -----------------------------------------------------------
setup_basic
ft_tools fj tea
STUB_TEA_403=1 ft_run "tea refused" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_eq "no stdout" "$FT_OUT" ""
ft_eq "one line on stderr" "$(wc -l <<<"$FT_ERR" | tr -d ' ')" 1
ft_has "names the server's words" "$FT_ERR" "token does not have at least one of required scope"
ft_has "names the path" "$FT_ERR" "repos/o/r/branch_protections"
ft_lacks "no tool line" "$FT_ERR" "tool="
ft_tools tea curl
STUB_TEA_403=1 STUB_CURL_HTTP=401 ft_run "both tools refused" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_tools curl
STUB_CURL_HTTP=401 ft_run "curl with no login" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_has "says a token is required" "$FT_ERR" "token is required"
STUB_CURL_HTTP=401 FORGEJO_TOOL=curl ft_run "forced curl, no login" "$S"
ft_eq "exit 77" "$FT_RC" 77
ft_tools tea
STUB_TEA_403=1 FORGEJO_TOOL=tea ft_run "forced tea refused" "$S"
ft_eq "exit 77" "$FT_RC" 77
STUB_TEA_403=other ft_run "a 403 about something else" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_tools tea curl
setup_basic
STUB_TEA_403=1 ft_run "tea refused, curl has a login" "$S"
ft_eq "curl takes over" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"

# --- a server error body -------------------------------------------------------------------------------------
ft_tools tea
ft_fixture "$K1" '{"message":"not found","url":"u"}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"not":"a list"}'
ft_run "not a list" "$S"
ft_eq "exit 1" "$FT_RC" 1

# --- --repo -----------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_branch_protections_limit_50_page_1' "$ROWS"
ft_fixture 'repos_x_y_branch_protections_limit_50_page_2' '[]'
ft_run "--repo" "$S" --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- usage ---------------------------------------------------------------------------------------------------------
ft_run "bad flag" "$S" --nope
ft_eq "exit 64" "$FT_RC" 64
ft_run "two branches" "$S" main dev
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad branch" "$S" 'a b'
ft_eq "exit 64" "$FT_RC" 64
ft_run "--repo with no value" "$S" --repo
ft_eq "exit 64" "$FT_RC" 64

ft_summary
