#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-ci-runs.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-ci-runs.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-ci-runs.sh
K1='repos_o_r_actions_runs_page_1_limit_50'
K2='repos_o_r_actions_runs_page_2_limit_50'
SHA=0123456789abcdef0123456789abcdef01234567

# run <id> <index> <status> <ref> <sha> <title>
run() {
  jq -nc --argjson id "$1" --argjson idx "$2" --arg st "$3" --arg ref "$4" --arg sha "$5" --arg t "$6" \
    '{id:$id, index_in_repo:$idx, status:$st, conclusion:null, prettyref:$ref, commit_sha:$sha, head_sha:null, title:$t,
      html_url:"https://git.grey.ooo/o/r/actions/runs/\($idx)"}'
}
wrap() { jq -sc '{total_count: length, workflow_runs: .}'; }

# Newest has the highest id. The list is in no order.
RUNS="$( { run 100 12 success main aaa "Merge one"; run 103 15 failure '#7' bbb "Pull seven"; run 101 13 running '#7' bbb "Pull seven"; run 102 14 success main "$SHA" "Merge two"; } | wrap)"

setup_basic() {
  ft_fixture "$K1" "$RUNS"
  ft_fixture "$K2" '{"total_count":4,"workflow_runs":[]}'
}

ft_read_cases setup_basic "$S"

# --- the rows --------------------------------------------------------------------------------------------
setup_basic
ft_run "default" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "newest first" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "103 102 101 100 "
ft_has "row 103" "$FT_OUT" "$(printf '103\t15\tfailure\t#7\tbbb\tPull seven\thttps://git.grey.ooo/o/r/actions/runs/15')"
ft_eq "seven columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "7 "
ft_lacks "no header" "$FT_OUT" "run-id"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
# On this Forgejo a request with no `page` ignores `limit` and returns every run. Always send it.
ft_has "page is always sent" "$(cat "$FT_WORK/calls.log")" "actions/runs?page=1&limit=50"
ft_lacks "never a request without page" "$(grep '^REQ' "$FT_WORK/calls.log")" "actions/runs "

# --- filters ------------------------------------------------------------------------------------------------
ft_run "branch main" "$S" --branch main
ft_eq "the two main runs" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "102 100 "
ft_run "branch of a pull request" "$S" --branch '#7'
ft_eq "the two runs of #7" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "103 101 "
ft_run "status" "$S" --status success
ft_eq "two success" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "102 100 "
ft_run "branch and status" "$S" --branch '#7' --status failure
ft_eq "one" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "103 "
ft_run "limit" "$S" --limit 2
ft_eq "the two newest" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "103 102 "
ft_run "unknown branch" "$S" --branch nope
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_run "short sha filters here only" "$S" --sha 01234567
ft_eq "one run" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "102 "
ft_lacks "no server filter for a short sha" "$(cat "$FT_WORK/calls.log")" "head_sha"
ft_fixture "${K1}_head_sha_${SHA}" "$RUNS"
ft_fixture "${K2}_head_sha_${SHA}" '{"total_count":4,"workflow_runs":[]}'
ft_run "full sha" "$S" --sha "$SHA"
ft_eq "exit" "$FT_RC" 0
ft_eq "one run" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "102 "
ft_has "server filter for a full sha" "$(cat "$FT_WORK/calls.log")" "head_sha=$SHA"

# --- paging ------------------------------------------------------------------------------------------------
mk() { jq -nc --argjson a "$1" --argjson b "$2" --arg ref "$3" '[range($a;$b) | {id:., index_in_repo:., status:"success", prettyref:$ref, commit_sha:"s", title:"t", html_url:"u"}] | {total_count:200, workflow_runs:.}'; }
ft_fixture "$K1" "$(mk 150 200 main)"
ft_fixture "$K2" "$(mk 100 150 '#9')"
ft_fixture 'repos_o_r_actions_runs_page_3_limit_50' "$(mk 50 100 '#9')"
ft_fixture 'repos_o_r_actions_runs_page_4_limit_50' '{"total_count":200,"workflow_runs":[]}'
ft_run "limit within one page reads one page" "$S" --limit 5
ft_eq "five rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5
ft_eq "one request" "$(grep -c '^REQ GET' "$FT_WORK/calls.log" | tr -d ' ' || true)" 1
ft_run "a filter reads on until the limit" "$S" --branch '#9' --limit 60
ft_eq "sixty rows from pages two and three" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 60
ft_eq "the newest id is 149" "$(sed -n 1p <<<"$FT_OUT" | cut -f1)" 149
ft_run "limit 0 reads every page" "$S" --limit 0
ft_eq "150 rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 150
ft_eq "four requests, the last one empty" "$(grep -c '^REQ GET' "$FT_WORK/calls.log" | tr -d ' ' || true)" 4
# A server that ignores `page` sends the same rows each time. The loop must stop.
ft_fixture "$K2" "$(mk 150 200 main)"
ft_run "a repeated page" "$S" --limit 0
ft_eq "rows read once" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 50
setup_basic

# --- clean output ----------------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -nc --arg esc "$ESC" '{total_count:1, workflow_runs:[{id:1, index_in_repo:1, status:"success", prettyref:"main",
  commit_sha:"s", title:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), html_url:"u"}]}')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "seven columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 7
setup_basic

# --- a server error -------------------------------------------------------------------------------------------------
ft_fixture "$K1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '[]'
ft_run "not a run list" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"total_count":0,"workflow_runs":[]}'
ft_run "empty" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
setup_basic

# --- --repo -------------------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_actions_runs_page_1_limit_50' "$RUNS"
ft_fixture 'repos_x_y_actions_runs_page_2_limit_50' '{"total_count":4,"workflow_runs":[]}'
ft_run "--repo" "$S" --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4

# --- usage ----------------------------------------------------------------------------------------------------------------
for args in "nope" "--branch" "--sha" "--sha xyz" "--sha 12" "--status" "--limit" "--limit x" "--limit -1" "--bogus" "--repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
