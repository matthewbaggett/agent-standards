#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-pr-list.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-pr-list.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-pr-list.sh
K1='repos_o_r_pulls_state_open_limit_50_page_1'
K2='repos_o_r_pulls_state_open_limit_50_page_2'

# Three pull requests, in no order. 9 has two labels and a milestone.
PRS='[
 {"number":5,"title":"Fix five","mergeable":true,"head":{"ref":"fix/five","sha":"aaaa"},"base":{"ref":"main"},"labels":[],"milestone":null},
 {"number":9,"title":"Add nine","mergeable":false,"head":{"ref":"feat/nine","sha":"bbbb"},"base":{"ref":"main"},"labels":[{"name":"bug"},{"name":"⏳in-progress"}],"milestone":{"title":"v2"}},
 {"number":7,"title":"Seven","mergeable":true,"head":{"ref":"feat/seven","sha":"cccc"},"base":{"ref":"develop"},"labels":[{"name":"bug"}],"milestone":{"title":"v1"}}
]'

setup_basic() {
  ft_fixture "$K1" "$PRS"
  ft_fixture "$K2" '[]'
  ft_fixture 'repos_o_r_pulls_state_all_limit_50_page_1' "$PRS"
  ft_fixture 'repos_o_r_pulls_state_all_limit_50_page_2' '[]'
  ft_fixture 'repos_o_r_pulls_state_closed_limit_50_page_1' '[]'
  ft_fixture 'repos_o_r_commits_aaaa_statuses_limit_50_page_1' '[{"id":1,"context":"x","status":"success"}]'
  ft_fixture 'repos_o_r_commits_aaaa_statuses_limit_50_page_2' '[]'
  ft_fixture 'repos_o_r_commits_bbbb_statuses_limit_50_page_1' '[{"id":1,"context":"x","status":"failure"}]'
  ft_fixture 'repos_o_r_commits_bbbb_statuses_limit_50_page_2' '[]'
  ft_fixture 'repos_o_r_commits_cccc_statuses_limit_50_page_1' '[]'
}

ft_read_cases setup_basic "$S"

# --- the rows ---------------------------------------------------------------------------------
setup_basic
ft_run "default" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "newest first" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 7 5 "
ft_has "row 9" "$FT_OUT" "$(printf '9\tAdd nine\tfeat/nine\tmain\tfalse\t\tbug,⏳in-progress\tv2')"
ft_has "row 5, no labels, no milestone" "$FT_OUT" "$(printf '5\tFix five\tfix/five\tmain\ttrue\t\t\t')"
ft_has "row 7 base" "$FT_OUT" "$(printf '7\tSeven\tfeat/seven\tdevelop\ttrue\t\tbug\tv1')"
ft_eq "eight columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "8 "
ft_lacks "no header" "$FT_OUT" "title"
ft_eq "no status calls without --ci" "$(grep -c 'statuses' "$FT_WORK/calls.log" | tr -d ' ' || true)" 0

# --- --ci ----------------------------------------------------------------------------------------
ft_run "with --ci" "$S" --ci
ft_eq "exit" "$FT_RC" 0
ft_eq "ci column" "$(cut -f1,6 <<<"$FT_OUT" | tr '\t\n' ': ')" "9:failure 7:none 5:success "
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- filters ---------------------------------------------------------------------------------------
ft_run "label" "$S" --label bug
ft_eq "two with bug" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 7 "
ft_run "two labels need both" "$S" --label bug --label "⏳in-progress"
ft_eq "only 9" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 "
ft_run "unknown label" "$S" --label nope
ft_eq "no rows" "$FT_OUT" ""
ft_eq "exit 0" "$FT_RC" 0
ft_run "milestone" "$S" --milestone v1
ft_eq "only 7" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "7 "
ft_run "unknown milestone" "$S" --milestone nope
ft_eq "no rows" "$FT_OUT" ""
ft_run "limit" "$S" --limit 2
ft_eq "the two newest" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 7 "
ft_run "label and limit" "$S" --label bug --limit 1
ft_eq "the newest with the label" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 "
ft_run "state all" "$S" --state all
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_has "asked for state=all" "$(cat "$FT_WORK/calls.log")" "state=all"
ft_run "state closed, none" "$S" --state closed
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""

# --- paging ------------------------------------------------------------------------------------------
ft_fixture "$K1" "$(jq -nc '[range(0;50) | {number:(1000-.), title:"t", mergeable:true, head:{ref:"h", sha:"z"}, base:{ref:"main"}, labels:[], milestone:null}]')"
ft_fixture "$K2" "$(jq -nc '[range(50;53) | {number:(1000-.), title:"t", mergeable:true, head:{ref:"h", sha:"z"}, base:{ref:"main"}, labels:[], milestone:null}]')"
ft_fixture 'repos_o_r_pulls_state_open_limit_50_page_3' '[]'
ft_run "paging" "$S"
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53
# A server that ignores `page` sends the same rows each time. The loop must stop.
ft_fixture "$K2" "$(jq -nc '[range(0;50) | {number:(1000-.), title:"t", mergeable:true, head:{ref:"h", sha:"z"}, base:{ref:"main"}, labels:[], milestone:null}]')"
ft_run "a repeated page" "$S"
ft_eq "rows read once" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 50
setup_basic

# --- clean output ---------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -nc --arg esc "$ESC" '[{number:1, title:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), mergeable:true,
  head:{ref:"h", sha:"z"}, base:{ref:"main"}, labels:[], milestone:null}]')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "eight columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 8
setup_basic

# --- a server error -------------------------------------------------------------------------------------
ft_fixture "$K1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"not":"a list"}'
ft_run "not a list" "$S"
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- an empty list ----------------------------------------------------------------------------------------
ft_fixture "$K1" '[]'
ft_run "empty" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
setup_basic

# --- --repo ---------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_pulls_state_open_limit_50_page_1' "$PRS"
ft_fixture 'repos_x_y_pulls_state_open_limit_50_page_2' '[]'
ft_run "--repo" "$S" --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- usage -------------------------------------------------------------------------------------------------------
for args in "nope" "--state" "--state bogus" "--label" "--limit x" "--limit -1" "--milestone" "--bogus" "--repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
