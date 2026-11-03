#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-issue-list.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-issue-list.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-issue-list.sh
K1='repos_o_r_issues_type_issues_state_open_limit_50_page_1'
K2='repos_o_r_issues_type_issues_state_open_limit_50_page_2'

ISSUES='[
 {"number":3,"title":"Three","state":"open","labels":[],"milestone":null},
 {"number":8,"title":"Eight","state":"open","labels":[{"name":"bug"},{"name":"⏳in-progress"}],"milestone":{"id":4,"title":"v2"}},
 {"number":5,"title":"Five","state":"open","labels":[{"name":"bug"}],"milestone":{"id":3,"title":"v1"}}
]'

setup_basic() {
  ft_fixture "$K1" "$ISSUES"
  ft_fixture "$K2" '[]'
  ft_fixture 'repos_o_r_issues_type_issues_state_all_limit_50_page_1' "$ISSUES"
  ft_fixture 'repos_o_r_issues_type_issues_state_all_limit_50_page_2' '[]'
}

ft_read_cases setup_basic "$S"

# --- the rows --------------------------------------------------------------------------------
setup_basic
ft_run "default" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "newest first" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "8 5 3 "
ft_has "row 8" "$FT_OUT" "$(printf '8\tEight\topen\tbug,⏳in-progress\tv2')"
ft_has "row 3" "$FT_OUT" "$(printf '3\tThree\topen\t\t')"
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "5 "
ft_has "asks for issues only, not pull requests" "$(cat "$FT_WORK/calls.log")" "type=issues"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- the query string ------------------------------------------------------------------------------
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_bug_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_bug_limit_50_page_2' '[]'
ft_run "label" "$S" --label bug
ft_eq "exit" "$FT_RC" 0
ft_eq "the two with bug" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "8 5 "
ft_has "the server filter" "$(cat "$FT_WORK/calls.log")" "labels=bug"
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_bug_2C_E2_8F_B3in_progress_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_bug_2C_E2_8F_B3in_progress_limit_50_page_2' '[]'
ft_run "two labels, the second with an emoji" "$S" --label bug --label "⏳in-progress"
ft_eq "exit" "$FT_RC" 0
ft_has "percent-encoded, comma-joined" "$(cat "$FT_WORK/calls.log")" "labels=bug%2C%E2%8F%B3in-progress"
ft_eq "only 8 has both" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "8 "
ft_fixture 'repos_o_r_issues_type_issues_state_open_q_two_20words_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_q_two_20words_limit_50_page_2' '[]'
ft_run "query" "$S" --query "two words"
ft_eq "exit" "$FT_RC" 0
ft_has "the text is encoded" "$(cat "$FT_WORK/calls.log")" "q=two%20words"
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_v1_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_v1_limit_50_page_2' '[]'
ft_run "milestone by title" "$S" --milestone v1
ft_eq "only 5" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "5 "
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_4_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_4_limit_50_page_2' '[]'
ft_run "milestone by id" "$S" --milestone 4
ft_eq "only 8" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "8 "

# The server returns every issue for a label that does not exist. The script filters again.
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_nope_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_labels_nope_limit_50_page_2' '[]'
ft_run "an unknown label" "$S" --label nope
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_nope_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_o_r_issues_type_issues_state_open_milestones_nope_limit_50_page_2' '[]'
ft_run "an unknown milestone" "$S" --milestone nope
ft_eq "no rows" "$FT_OUT" ""

ft_run "state all" "$S" --state all
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_run "limit" "$S" --limit 2
ft_eq "the two newest" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "8 5 "

# --- paging --------------------------------------------------------------------------------------------
mk() { jq -nc --argjson a "$1" --argjson b "$2" '[range($a;$b) | {number:(1000-.), title:"t", state:"open", labels:[], milestone:null}]'; }
ft_fixture "$K1" "$(mk 0 50)"
ft_fixture "$K2" "$(mk 50 53)"
ft_fixture 'repos_o_r_issues_type_issues_state_open_limit_50_page_3' '[]'
ft_run "paging" "$S"
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53
ft_fixture "$K2" "$(mk 0 50)"
ft_run "a repeated page" "$S"
ft_eq "rows read once" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 50
setup_basic

# --- clean output ---------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -nc --arg esc "$ESC" '[{number:1, title:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), state:"open",
  labels:[{name:"x\ty"}], milestone:{title:"m\nn"}}]')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 5
setup_basic

# --- a server error ----------------------------------------------------------------------------------------
ft_fixture "$K1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '[]'
ft_run "empty" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
setup_basic

# --- --repo ----------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_issues_type_issues_state_open_limit_50_page_1' "$ISSUES"
ft_fixture 'repos_x_y_issues_type_issues_state_open_limit_50_page_2' '[]'
ft_run "--repo" "$S" --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- usage ------------------------------------------------------------------------------------------------------
for args in "nope" "--state" "--state bogus" "--label" "--query" "--limit x" "--milestone" "--bogus" "--repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
