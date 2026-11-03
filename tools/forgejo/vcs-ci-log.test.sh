#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-ci-log.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-ci-log.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
export FORGEJO_RETRY_SLEEP=0

S=forgejo-ci-log.sh
K='repos_o_r_actions_jobs_901_logs'

# The log is plain text. A fixture holds it as the server sends it.
LOG=$'2026-10-04T13:04:21.6280445Z Runner received task\n2026-10-04T13:04:21.6296785Z workflow prepared\n2026-10-04T13:04:25.5973048Z step failed: exit 1\n2026-10-04T13:04:25.6428559Z Job failed\n'

setup_basic() { ft_fixture "$K" "$LOG"; }

ft_read_cases setup_basic "$S" 901

# --- the text ---------------------------------------------------------------------------------------
setup_basic
ft_run "log" "$S" 901
ft_eq "exit" "$FT_RC" 0
ft_eq "four lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_eq "first line as written" "$(sed -n 1p <<<"$FT_OUT")" "2026-10-04T13:04:21.6280445Z Runner received task"
ft_eq "last line as written" "$(sed -n 4p <<<"$FT_OUT")" "2026-10-04T13:04:25.6428559Z Job failed"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_has "the log route" "$(cat "$FT_WORK/calls.log")" "repos/o/r/actions/jobs/901/logs"

# --- --tail ------------------------------------------------------------------------------------------
ft_run "tail 2" "$S" 901 --tail 2
ft_eq "exit" "$FT_RC" 0
ft_eq "two lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_eq "the last two" "$(sed -n 1p <<<"$FT_OUT")" "2026-10-04T13:04:25.5973048Z step failed: exit 1"
ft_run "tail before the id" "$S" --tail 1 901
ft_eq "one line" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_run "tail longer than the log" "$S" 901 --tail 99
ft_eq "all four" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_run "tail 0 means all" "$S" 901 --tail 0
ft_eq "all four" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4

# --- an empty log, a long log, a log that looks like JSON --------------------------------------------------
ft_fixture "$K" ''
ft_run "empty log" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no output" "$FT_OUT" ""
ft_has "tool line still printed" "$FT_ERR" "forgejo: tool=tea"
ft_fixture "$K" "$(jq -nr '[range(0;5000) | "line \(.)"] | join("\n")')"
ft_run "long log" "$S" 901
ft_eq "5000 lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 5000
ft_run "long log, tail" "$S" 901 --tail 3
ft_eq "the last line" "$(tail -n1 <<<"$FT_OUT")" "line 4999"
ft_fixture "$K" '{"step":"a JSON line in a log"}'
ft_run "a log that is a JSON object" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_has "text kept" "$FT_OUT" "a JSON line in a log"
setup_basic

# --- clean output ---------------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K" "${ESC}[31mred${ESC}[0m STYLE() ⁨x⁩"$'\nplain\n'
ft_run "clean" "$S" 901
ft_clean_output "clean"
ft_eq "colour code gone" "$(sed -n 1p <<<"$FT_OUT")" "red  x"
setup_basic

# --- a server error ---------------------------------------------------------------------------------------------
# An unknown route answers in plain text, and `tea api` exits 0 for it.
STUB_TEA_404=text FORGEJO_TOOL=tea ft_run "tea plain-text 404" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
STUB_TEA_404=text ft_run "an unforced plain-text 404 falls to curl" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_has "curl answered" "$FT_ERR" "forgejo: tool=curl"
# An unknown job gives an error object with no `errors` key.
STUB_TEA_404=short FORGEJO_TOOL=tea ft_run "tea short error object" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "tea full error object" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_run "job not found" "$S" 902
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
setup_basic

# --- a wrapper job has no log file -----------------------------------------------------------------------------------
# The server answers 500 with this message for a job that calls a reusable workflow.
ft_fixture 'repos_o_r_actions_jobs_903_logs' '{"message":"open logs for task 114847: dbfs open \"actions_log/\": file does not exist","url":"https://git.grey.ooo/api/swagger"}'
ft_run "wrapper job, default tool" "$S" 903
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_has "says the job has no log" "$FT_ERR" "job 903 has no log"
ft_has "points at the jobs list" "$FT_ERR" "forgejo-ci-jobs.sh"
FORGEJO_TOOL=curl ft_run "wrapper job, curl" "$S" 903
ft_eq "exit 1" "$FT_RC" 1
ft_has "says the job has no log" "$FT_ERR" "job 903 has no log"
# Another failure keeps the plain error and gets no reason line.
STUB_TEA_404=short FORGEJO_TOOL=tea ft_run "other error" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no no-log reason" "$FT_ERR" "has no log"
setup_basic

# --- the retry: up to three tries, one after the other ----------------------------------------------------------
tries() { grep -c '^REQ GET .*jobs/901/logs' "$FT_WORK/calls.log" | tr -d ' ' || true; }
FORGEJO_TOOL=tea STUB_TEA_FAIL_FIRST=1 ft_run "one failed read, then it works" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_eq "four lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_has "says it will try again" "$FT_ERR" "try 1 of 3 failed"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
FORGEJO_TOOL=tea STUB_TEA_FAIL_FIRST=2 ft_run "two failed reads, then it works" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_eq "four lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_eq "the third read worked" "$(tries)" 1
FORGEJO_TOOL=tea STUB_TEA_FAIL_FIRST=3 ft_run "three failed reads give up" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_has "says why" "$FT_ERR" "tea failed on repos/o/r/actions/jobs/901/logs"
ft_lacks "no try 3 retry notice" "$FT_ERR" "try 3 of 3"
FORGEJO_TOOL=tea STUB_TEA_FAIL=1 ft_run "a read that always fails" "$S" 901
ft_eq "exit 1" "$FT_RC" 1
ft_has "two notices of a retry" "$FT_ERR" "try 2 of 3 failed"
# A usage error or a missing tool can't change, so there is no retry.
FORGEJO_TOOL=bogus ft_run "a bad tool is not retried" "$S" 901
ft_eq "exit 64" "$FT_RC" 64
ft_lacks "no retry notice" "$FT_ERR" "Trying again"
ft_tools
ft_run "no tool is not retried" "$S" 901
ft_eq "exit 69" "$FT_RC" 69
ft_lacks "no retry notice" "$FT_ERR" "Trying again"
ft_tools fj tea curl
setup_basic
# Without a forced tool, `tea` fails and `curl` answers inside the same try.
STUB_TEA_FAIL=1 ft_run "tea fails, curl answers, one try" "$S" 901
ft_eq "exit 0" "$FT_RC" 0
ft_lacks "no retry notice" "$FT_ERR" "Trying again"

# --- --repo ---------------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_actions_jobs_901_logs' "$LOG"
ft_run "--repo" "$S" 901 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "four lines" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4

# --- usage ------------------------------------------------------------------------------------------------------------
for args in "" "x" "901 902" "901 --nope" "-9" "901 --tail" "901 --tail x" "901 --tail -1" "901 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
