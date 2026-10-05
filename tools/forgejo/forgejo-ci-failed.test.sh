#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-ci-failed.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-ci-failed.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
export FORGEJO_RETRY_SLEEP=0

S=forgejo-ci-failed.sh
SHA=0123456789abcdef0123456789abcdef01234567
OTHER=fedcba9876543210fedcba9876543210fedcba98
KP='repos_o_r_pulls_7'
KS1="repos_o_r_commits_${SHA}_statuses_limit_50_page_1"
KS2="repos_o_r_commits_${SHA}_statuses_limit_50_page_2"
KR="repos_o_r_actions_runs_page_1_limit_50_head_sha_${SHA}"
KJ='repos_o_r_actions_runs_900_jobs'
KC="repos_o_r_git_commits_0123456"

# The run index is 50 and its id is 900. The job indexes are 0, 1, and 2, and the job ids are 1000,
# 1001, and 1002. The pairs differ on purpose.
STOPPED='2026-10-04T13:04:21.6280445Z ::error::E2E_STOPPED: Test or Lint failed on this commit before the suite started. This is not an E2E failure.'
LOG_E2E=$'2026-10-04T13:04:20.1000000Z Runner received task\n'"$STOPPED"$'\n2026-10-04T13:04:22.0000000Z Job failed\n'
LOG_UNIT=$'2026-10-04T13:04:20.1000000Z Runner received task\n2026-10-04T13:04:22.0000000Z step failed: exit 1\n'

# st <context> <status> <url>...: a status list. Arguments come in triples.
st() {
  local rows=() id=100
  while [ $# -gt 0 ]; do
    rows+=("$(jq -nc --argjson id "$id" --arg c "$1" --arg s "$2" --arg u "$3" '{id:$id, context:$c, status:$s, target_url:$u}')")
    id=$((id - 1))
    shift 3
  done
  printf '%s\n' "${rows[@]}" | jq -sc .
}
runs() { # runs <index> <id> <sha>...
  local rows=()
  while [ $# -gt 0 ]; do
    rows+=("$(jq -nc --argjson i "$1" --argjson id "$2" --arg s "$3" '{id:$id, index_in_repo:$i, commit_sha:$s, status:"failure"}')")
    shift 3
  done
  printf '%s\n' "${rows[@]}" | jq -sc '{workflow_runs: .}'
}
jobs3() {
  jq -nc '[{id:1000,run_id:900,attempt:1,name:"Lint",status:"success"},
           {id:1001,run_id:900,attempt:1,name:"E2E (Playwright)",status:"failure"},
           {id:1002,run_id:900,attempt:1,name:"Unit",status:"failure"}]'
}

setup_basic() {
  ft_fixture "$KP" "$(jq -nc --arg sha "$SHA" '{number:7, head:{sha:$sha}}')"
  ft_fixture "$KS1" "$(st \
    'CI / Lint (pull_request)' success '/o/r/actions/runs/50/jobs/0' \
    'CI / E2E (Playwright) (pull_request)' failure '/o/r/actions/runs/50/jobs/1' \
    'CI / Unit (pull_request)' failure '/o/r/actions/runs/50/jobs/2' \
    'Tracker / Lint (pull_request_target)' success '/o/r/actions/runs/49/jobs/0')"
  ft_fixture "$KS2" '[]'
  ft_fixture "$KR" "$(runs 50 900 "$SHA" 49 899 "$SHA")"
  ft_fixture "$KJ" "$(jobs3)"
  ft_fixture 'repos_o_r_actions_jobs_1001_logs' "$LOG_E2E"
  ft_fixture 'repos_o_r_actions_jobs_1002_logs' "$LOG_UNIT"
  ft_fixture "$KC" "$(jq -nc --arg sha "$SHA" '{sha:$sha}')"
}

ft_read_cases setup_basic "$S" 7

# --- the rows ------------------------------------------------------------------------------------
setup_basic
ft_run "a pull request" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "two red rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_eq "the E2E row: run id, job id, name, first error" "$(sed -n 1p <<<"$FT_OUT")" \
  "$(printf '900\t1001\tE2E (Playwright)\tE2E_STOPPED: Test or Lint failed on this commit before the suite started. This is not an E2E failure.')"
ft_eq "the unit row, no error line" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '900\t1002\tUnit\t')"
ft_eq "four columns" "$(awk -F'\t' '{print NF}' <<<"$(sed -n 2p <<<"$FT_OUT")")" 4
ft_lacks "a green job has no row" "$FT_OUT" "$(printf '\t1000\t')"
ft_has "the tool line" "$FT_ERR" "forgejo: tool=tea"
ft_clean_output "rows"

# --- the calls --------------------------------------------------------------------------------------
calls="$(cat "$FT_WORK/calls.log")"
ft_has "reads the pull request" "$calls" "pulls/7"
ft_has "reads the runs of the head commit, with page" "$calls" "actions/runs?page=1&limit=50&head_sha=$SHA"
ft_has "reads the jobs of the run id, not the index" "$calls" "actions/runs/900/jobs"
ft_has "reads the log of the job id, not the index" "$calls" "actions/jobs/1001/logs"
ft_lacks "no read by run index" "$calls" "actions/runs/50/jobs"
ft_lacks "no read by job index" "$calls" "actions/jobs/1/logs"
ft_eq "log reads in order" "$(grep '^REQ' "$FT_WORK/calls.log" | grep -o 'actions/jobs/[0-9]*/logs' | tr '\n' ' ')" \
  "actions/jobs/1001/logs actions/jobs/1002/logs "

# --- a sha ---------------------------------------------------------------------------------------------------
ft_run "a full sha" "$S" "$SHA"
ft_eq "exit" "$FT_RC" 0
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_lacks "no pull request read" "$(cat "$FT_WORK/calls.log")" "pulls/"
ft_run "a short sha" "$S" 0123456
ft_eq "exit" "$FT_RC" 0
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_has "resolves the full sha" "$(cat "$FT_WORK/calls.log")" "git/commits/0123456"
ft_run "an upper-case sha" "$S" "$(tr 'a-f' 'A-F' <<<"$SHA")"
ft_eq "exit" "$FT_RC" 0
ft_run "a short sha the server does not know" "$S" 1234567
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""

# --- the sha check (finding 3) --------------------------------------------------------------------------------
ft_fixture "$KR" "$(runs 50 900 "$OTHER" 49 899 "$SHA")"
ft_run "a run of another commit" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no row printed" "$FT_OUT" ""
ft_has "says why" "$FT_ERR" "belongs to commit $OTHER"
ft_has "names the wrong log" "$FT_ERR" "wrong log"
ft_eq "no log was read" "$(grep -c 'actions/jobs/' "$FT_WORK/calls.log" || true)" 0
ft_fixture "$KR" "$(runs 49 899 "$SHA")"
ft_run "the run index is not in the list" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no row printed" "$FT_OUT" ""
ft_has "says which run" "$FT_ERR" "run index 50"
ft_fixture "$KR" '{"workflow_runs":null}'
ft_run "the run list is no list" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- finding the job ----------------------------------------------------------------------------------------------
# A job that a re-run repeats: the newest attempt wins.
ft_fixture "$KJ" "$(jq -nc '[{id:1000,attempt:1,name:"Lint"},{id:1001,attempt:1,name:"E2E (Playwright)"},
  {id:1002,attempt:1,name:"Unit"},{id:1005,attempt:2,name:"Unit"}]')"
ft_fixture 'repos_o_r_actions_jobs_1005_logs' "$LOG_UNIT"
ft_run "a re-run job" "$S" 7
ft_has "the newest attempt" "$FT_OUT" "$(printf '900\t1005\tUnit\t')"
ft_lacks "not the old attempt" "$FT_OUT" "$(printf '\t1002\t')"
# A name with no match falls back to the job index, a place in the list sorted by id.
ft_fixture "$KS1" "$(st 'CI / Gone (pull_request)' failure '/o/r/actions/runs/50/jobs/2')"
ft_fixture "$KJ" "$(jobs3)"
ft_run "no name match" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "the job at index 2" "$FT_OUT" "$(printf '900\t1002\tUnit\t')"
ft_fixture "$KS1" "$(st 'CI / Gone (pull_request)' failure '/o/r/actions/runs/50/jobs/9')"
ft_run "no name match, no job at the index" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no row" "$FT_OUT" ""
# A wrapped job list.
setup_basic
ft_fixture "$KJ" "$(jobs3 | jq -c '{workflow_jobs: .}')"
ft_run "a wrapped job list" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_fixture "$KJ" '{"nope":1}'
ft_run "a job list that is no list" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
setup_basic
# A context with no workflow prefix and a state word of its own.
ft_fixture "$KS1" "$(st 'Unit' error '/o/r/actions/runs/50/jobs/2')"
ft_run "an error state with a bare context" "$S" 7
ft_eq "the unit row" "$FT_OUT" "$(printf '900\t1002\tUnit\t')"
setup_basic

# --- the first error line (finding 5) ----------------------------------------------------------------------------------
ft_fixture 'repos_o_r_actions_jobs_1002_logs' $'a\n  ::error file=x.sh,line=3::First problem\n::error::Second problem\n'
ft_run "an error line with properties" "$S" 7
ft_has "the first error only, no marker" "$FT_OUT" "$(printf '1002\tUnit\tFirst problem')"
ft_lacks "not the second" "$FT_OUT" "Second problem"
ft_fixture 'repos_o_r_actions_jobs_1002_logs' $'plain\n::warning::only a warning\n'
ft_run "a warning is not an error" "$S" 7
ft_eq "empty error column" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '900\t1002\tUnit\t')"
ft_fixture 'repos_o_r_actions_jobs_1002_logs' $'\033[31m::error::red text\033[0m\n'
ft_run "a colour code" "$S" 7
ft_clean_output "colour codes"
ft_has "text kept" "$FT_OUT" "red text"
ft_fixture 'repos_o_r_actions_jobs_1002_logs' $'::error::a\tb\n'
ft_run "a tab in the error line" "$S" 7
ft_eq "still four columns" "$(awk -F'\t' '{print NF}' <<<"$(sed -n 2p <<<"$FT_OUT")")" 4
setup_basic

# --- a log that will not read (finding 4) -----------------------------------------------------------------------------------
rm -f "$FT_WORK/fix/repos_o_r_actions_jobs_1002_logs.json"
FORGEJO_TOOL=tea ft_run "an unreadable log" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "the E2E row is whole" "$(sed -n 1p <<<"$FT_OUT" | cut -f1-3)" "$(printf '900\t1001\tE2E (Playwright)')"
ft_eq "the unit row says so" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '900\t1002\tUnit\t(log unreadable)')"
ft_has "names the job" "$FT_ERR" "could not read the log of job 1002"
ft_eq "three tries of the log" "$(grep -c '^REQ.*actions/jobs/1002/logs' "$FT_WORK/calls.log" | tr -d ' ')" 3
setup_basic

# --- no red status ----------------------------------------------------------------------------------------------------------
ft_fixture "$KS1" "$(st 'CI / Lint (pull_request)' success '/o/r/actions/runs/50/jobs/0' 'CI / Slow (pull_request)' pending '/o/r/actions/runs/50/jobs/3')"
ft_run "all green or pending" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_fixture "$KS1" '[]'
ft_run "no statuses" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
# A red status with no run address is named and skipped. The others still print.
ft_fixture "$KS1" "$(st 'ext / build (push)' failure 'https://ci.example.com/b/1' 'CI / Unit (pull_request)' failure '/o/r/actions/runs/50/jobs/2')"
ft_run "a status with no run address" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "only the Actions row" "$FT_OUT" "$(printf '900\t1002\tUnit\t')"
ft_has "names the skipped status" "$FT_ERR" "'ext / build (push)' has no run address"
setup_basic

# --- a server error -------------------------------------------------------------------------------------------------------------
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "pull request not found" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_fixture 'repos_o_r_pulls_9' '{"number":9}'
ft_run "pull request with no head" "$S" 9
ft_eq "exit 1" "$FT_RC" 1
ft_has "says why" "$FT_ERR" "no head commit for pull request 9"

# --- --repo ---------------------------------------------------------------------------------------------------------------------------
ft_tools fj tea curl
for f in "$FT_WORK"/fix/repos_o_r_*.json; do cp "$f" "${f/repos_o_r_/repos_x_y_}"; done
ft_run "--repo" "$S" 7 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_has "the other repo" "$(cat "$FT_WORK/calls.log")" "repos/x/y/pulls/7"

# --- usage ---------------------------------------------------------------------------------------------------------------------------------
for args in "" "x" "7 8" "abc" "0123456789abcdef0123456789abcdef012345678" "7 --nope" "-9" "7 --repo" "0123456z"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
