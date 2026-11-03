#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-stopwatch.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-stopwatch.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-stopwatch.sh
K1='user_stopwatches_limit_50_page_1'
K2='user_stopwatches_limit_50_page_2'

ONE='[{"created":"2026-10-04T13:00:00+01:00","seconds":125,"duration":"2m5s","issue_index":219,"issue_title":"Build it","repo_name":"agent-standards","repo_owner_name":"Grey.ooo"}]'

# The list is empty: no stopwatch runs. This is the state a sweep wants.
setup_basic() {
  ft_fixture "$K1" '[]'
  ft_fixture "$K2" '[]'
}

ft_read_cases setup_basic "$S"

# --- none running ----------------------------------------------------------------------------------
setup_basic
ft_run "none running" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_run "check, none running" "$S" --check
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- one running ---------------------------------------------------------------------------------------
ft_fixture "$K1" "$ONE"
ft_run "one running" "$S"
ft_eq "exit 0 without --check" "$FT_RC" 0
ft_eq "the row" "$FT_OUT" "$(printf 'Grey.ooo/agent-standards\t219\t125\t2026-10-04T13:00:00+01:00')"
ft_eq "four columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 4
ft_lacks "no header" "$FT_OUT" "repo"
ft_run "check, one running" "$S" --check
ft_eq "exit 2 says found" "$FT_RC" 2
ft_eq "the row still prints" "$FT_OUT" "$(printf 'Grey.ooo/agent-standards\t219\t125\t2026-10-04T13:00:00+01:00')"
ft_has "tool line still prints" "$FT_ERR" "forgejo: tool=tea"

# --- two running, and paging -----------------------------------------------------------------------------
ft_fixture "$K1" "$(jq -nc '[range(0;50) | {created:"t", seconds:., issue_index:., repo_name:"r", repo_owner_name:"o"}]')"
ft_fixture "$K2" "$(jq -nc '[range(50;52) | {created:"t", seconds:., issue_index:., repo_name:"r", repo_owner_name:"o"}]')"
ft_fixture 'user_stopwatches_limit_50_page_3' '[]'
ft_run "two pages" "$S"
ft_eq "52 rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 52
# A server that ignores `page` sends the same rows each time. The loop must stop.
ft_fixture "$K2" "$(jq -nc '[range(0;50) | {created:"t", seconds:., issue_index:., repo_name:"r", repo_owner_name:"o"}]')"
ft_run "a repeated page" "$S"
ft_eq "rows read once" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 50
setup_basic

# --- missing fields ----------------------------------------------------------------------------------------
ft_fixture "$K1" '[{"issue_index":3}]'
ft_run "sparse row" "$S"
ft_eq "exit 0" "$FT_RC" 0
ft_eq "the row" "$FT_OUT" "$(printf '/\t3\t0\t')"
setup_basic

# --- clean output --------------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -nc --arg esc "$ESC" '[{created:"a\tb", seconds:1, issue_index:1, repo_name:("r " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), repo_owner_name:"o\nx"}]')"
ft_run "clean" "$S"
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "four columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 4
setup_basic

# --- a server error -------------------------------------------------------------------------------------------
# The endpoint needs a login. Without one the server answers 401, and curl fails.
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "curl, no login" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_fixture "$K1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S"
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"not":"a list"}'
ft_run "not a list" "$S"
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- usage -----------------------------------------------------------------------------------------------------
for args in "nope" "--bogus" "--check x" "--repo o/r" "7"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
