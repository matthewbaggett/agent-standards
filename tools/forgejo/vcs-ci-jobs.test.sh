#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-ci-jobs.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-ci-jobs.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-ci-jobs.sh
K='repos_o_r_actions_runs_55_jobs'

# This Forgejo sends a bare array. `task_id` is a different id space from `id`.
JOBS='[
 {"id":902,"run_id":55,"attempt":1,"name":"E2E (Playwright)","runs_on":["ubuntu-latest"],"task_id":7002,"status":"failure"},
 {"id":901,"run_id":55,"attempt":1,"name":"lint","runs_on":["ubuntu-latest"],"task_id":7001,"status":"success"},
 {"id":903,"run_id":55,"attempt":2,"name":"E2E (Playwright)","runs_on":["ubuntu-latest"],"task_id":7003,"status":"running"},
 {"id":904,"run_id":55,"attempt":1,"name":"Vale","needs":["vale.lint"],"runs_on":[],"task_id":7004,"status":"success"},
 {"id":905,"run_id":55,"attempt":1,"name":"Vale (cancelled)","needs":["vale.lint"],"task_id":0,"status":"cancelled"}
]'

setup_basic() { ft_fixture "$K" "$JOBS"; }

ft_read_cases setup_basic "$S" 55

# --- the rows --------------------------------------------------------------------------------------
setup_basic
ft_run "jobs" "$S" 55
ft_eq "exit" "$FT_RC" 0
ft_eq "ordered by job id" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "901 902 903 904 905 "
ft_has "row 902" "$FT_OUT" "$(printf '902\tE2E (Playwright)\tfailure\t1\t')"
ft_has "a re-run is a higher attempt" "$FT_OUT" "$(printf '903\tE2E (Playwright)\trunning\t2\t')"
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "5 "
ft_eq "a job with a runner has no note" "$(awk -F'\t' '$1 == 901 {print "[" $5 "]"}' <<<"$FT_OUT")" "[]"
ft_eq "wrapper job is marked" "$(awk -F'\t' '$1 == 904 {print $5}' <<<"$FT_OUT")" "no-log"
ft_eq "wrapper job with no runs_on key is marked" "$(awk -F'\t' '$1 == 905 {print $5}' <<<"$FT_OUT")" "no-log"
ft_eq "only the wrappers are marked" "$(awk -F'\t' '$5 == "no-log"' <<<"$FT_OUT" | wc -l | tr -d ' ')" 2
ft_lacks "the task id is not printed" "$FT_OUT" 7002
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# A newer Forgejo may wrap the list. Both shapes work.
ft_fixture "$K" "$(jq -nc --argjson j "$JOBS" '{workflow_jobs:$j, total_count:3}')"
ft_run "wrapped list" "$S" 55
ft_eq "exit" "$FT_RC" 0
ft_eq "five rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5

# --- a missing attempt, an empty list -------------------------------------------------------------------
ft_fixture "$K" '[{"id":1,"name":"j","runs_on":["x"],"status":"waiting"}]'
ft_run "no attempt field" "$S" 55
ft_eq "attempt defaults to 1" "$FT_OUT" "$(printf '1\tj\twaiting\t1\t')"
ft_fixture "$K" '[]'
ft_run "no jobs" "$S" 55
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
setup_basic

# --- clean output --------------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K" "$(jq -nc --arg esc "$ESC" '[{id:1, name:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), status:"success", attempt:1}]')"
ft_run "clean" "$S" 55
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 5
setup_basic

# --- a server error ------------------------------------------------------------------------------------------------
ft_fixture "$K" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S" 55
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K" '{"not":"a list"}'
ft_run "not a list" "$S" 55
ft_eq "exit 1" "$FT_RC" 1
ft_run "run not found" "$S" 56
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- --repo ------------------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_actions_runs_55_jobs' "$JOBS"
ft_run "--repo" "$S" 55 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5

# --- a web address -------------------------------------------------------------------------------------------------
# The address holds the number of the run, not its id. The script finds the id in the list.
mkruns() { # <count> <first index>: a page of runs, newest first, with ids 1000 above the index
  jq -nc --argjson n "$1" --argjson top "$2" \
    '{workflow_runs: [range(0; $n) | {id: (1000 + $top - .), html_url: ("https://git.example.test/o/r/actions/runs/" + (($top - .) | tostring))}]}'
}
ft_fixture 'repos_o_r_actions_runs_limit_50_page_1' "$(mkruns 50 1900)"
ft_fixture 'repos_o_r_actions_runs_limit_50_page_2' "$(mkruns 50 1850)"
ft_fixture 'repos_o_r_actions_runs_2835_jobs' "$JOBS"
ft_run "address on page 2" "$S" https://git.example.test/o/r/actions/runs/1835
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows of run id 2835" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5
ft_fixture 'repos_x_y_actions_runs_limit_50_page_1' "$(mkruns 3 12 | sed 's#/o/r/#/x/y/#g')"
ft_fixture 'repos_x_y_actions_runs_1011_jobs' "$JOBS"
ft_run "address of a job, repo from the address" "$S" https://git.example.test/x/y/actions/runs/11/jobs/0
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5
ft_run "number not on a short last page" "$S" https://git.example.test/x/y/actions/runs/99
ft_eq "exit 1" "$FT_RC" 1
ft_has "says why" "$FT_ERR" "run number 99 is not in the newest 250 runs"
ft_run "index 1 does not match index 11" "$S" https://git.example.test/x/y/actions/runs/1
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- usage ------------------------------------------------------------------------------------------------------------------
for args in "" "x" "55 56" "55 --nope" "-5" "55 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
