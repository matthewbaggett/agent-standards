#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-time.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-time.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-time.sh

log() { cat "$FT_WORK/calls.log"; }

fixtures() {
  # Issue 7 holds three entries: two by ann, one by bob. Seconds: 300, 5100, 60.
  ft_fixture 'repos_o_r_issues_7_times_limit_50_page_1' \
    '[{"id":1,"user_name":"ann","time":300,"created":"2026-10-04T01:00:00Z","issue":{"number":7}},{"id":2,"user_name":"bob","time":5100,"created":"2026-10-04T02:00:00Z","issue":{"number":7}},{"id":3,"user_name":"ann","time":60,"created":"2026-10-04T03:00:00Z","issue":{"number":7}}]'
  ft_fixture 'repos_o_r_issues_7_times_limit_50_page_2' '[]'
  # The same list, as the answer to the read after a write. Two entries are old, and one is new.
  ft_fixture 'repos_o_r_issues_7_times' \
    '[{"id":1,"time":300},{"id":2,"time":5100},{"id":3,"time":60}]'
  ft_fixture 'repos_o_r_issues_8_times_limit_50_page_1' '[]'
  # The whole repo: two pages.
  ft_fixture 'repos_o_r_times_limit_50_page_1' \
    '[{"id":1,"user_name":"ann","time":300,"created":"2026-10-04T01:00:00Z","issue":{"number":7}},{"id":4,"user_name":"ann","time":600,"created":"2026-10-04T04:00:00Z","issue":{"number":9}}]'
  ft_fixture 'repos_o_r_times_limit_50_page_2' \
    '[{"id":5,"user_name":"bob","time":1200,"created":"2026-10-04T05:00:00Z","issue":{"number":9}}]'
  ft_fixture 'repos_o_r_times_limit_50_page_3' '[]'
  ft_fixture 'user' '{"login":"ann"}'
  ft_fixture 'POST_repos_o_r_issues_7_times' '{"id":3,"time":5100}'
  ft_fixture 'repos_x_y_issues_7_times_limit_50_page_1' '[{"id":9,"user_name":"zed","time":30,"created":"2026-10-04T06:00:00Z","issue":{"number":7}}]'
  ft_fixture 'repos_x_y_issues_7_times_limit_50_page_2' '[]'
}

ft_tools fj tea curl
fixtures

# === add ======================================================================
ft_run "add 1h25m" "$S" add 7 1h25m
ft_eq "exit" "$FT_RC" 0
ft_eq "ok and the new total" "$FT_OUT" "$(printf 'ok\t5460\t1h31m0s')"
ft_has "tool line is tea, never fj" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_has "request holds seconds" "$(log)" 'REQ POST repos/o/r/issues/7/times {"time":5100}'
ft_run "add 90m" "$S" add 7 90m
ft_has "seconds" "$(log)" '{"time":5400}'
ft_run "add 45s" "$S" add 7 45s
ft_has "seconds" "$(log)" '{"time":45}'
ft_run "add 2h5m30s" "$S" add 7 2h5m30s
ft_has "seconds" "$(log)" '{"time":7530}'
ft_run "add 08m, no octal trap" "$S" add 7 08m
ft_has "seconds" "$(log)" '{"time":480}'
FORGEJO_TOOL=curl ft_run "add, curl" "$S" add 7 5m
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_has "method" "$(log)" "-X POST"
ft_clean_output "add"

STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "add, tea 404 body" "$S" add 7 5m
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no output" "$FT_OUT" ""
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_TEA_FAIL=1 ft_run "add, tea fails" "$S" add 7 5m
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed write" "$(ft_calls curl)" 0
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "add, curl fails" "$S" add 7 5m
ft_eq "exit 1" "$FT_RC" 1
FORGEJO_TOOL=fj ft_run "add forced to fj" "$S" add 7 5m
ft_eq "exit 69" "$FT_RC" 69

# The write works but the read of the total fails. The time is logged, so the exit is 0.
rm "$FT_WORK/fix/repos_o_r_issues_7_times.json"
ft_run "add, the read of the total fails" "$S" add 7 5m
ft_eq "exit 0 because the write is done" "$FT_RC" 0
ft_eq "only ok" "$FT_OUT" ok
ft_has "a warning" "$FT_ERR" "the time is logged"
ft_eq "one POST only" "$(grep -cF 'REQ POST' "$FT_WORK/calls.log" || true)" 1
fixtures

# === list =====================================================================
ft_run "list one issue" "$S" list 7
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "first row" "$(sed -n 1p <<<"$FT_OUT")" "$(printf '1\tann\t300\t2026-10-04T01:00:00Z\t7')"
ft_eq "five columns on every row" "$(awk -F'\t' 'NF != 5' <<<"$FT_OUT" | wc -l | tr -d ' ')" 0
ft_clean_output "list"
ft_run "list one issue, --mine" "$S" list 7 --mine
ft_eq "only the rows of ann" "$(cut -f2 <<<"$FT_OUT" | sort -u)" ann
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_run "list, no entries" "$S" list 8
ft_eq "exit" "$FT_RC" 0
ft_eq "no output" "$FT_OUT" ""
ft_run "list, the whole repo, two pages" "$S" list
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "the issue column" "$(cut -f5 <<<"$FT_OUT" | tr '\n' ' ')" "7 9 9 "
ft_run "list, the whole repo, --mine" "$S" list --mine
ft_eq "rows of ann" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "1 4 "
ft_run "list with --repo" "$S" list 7 --repo x/y
ft_eq "row" "$FT_OUT" "$(printf '9\tzed\t30\t2026-10-04T06:00:00Z\t7')"
FORGEJO_TOOL=curl ft_run "list, curl" "$S" list 7
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# A server that ignores `page` sends page one again. The loop must stop.
ft_fixture 'repos_o_r_issues_7_times_limit_50_page_2' "$(cat "$FT_WORK/fix/repos_o_r_issues_7_times_limit_50_page_1.json")"
ft_run "list, a server that ignores page" "$S" list 7
ft_eq "exit" "$FT_RC" 0
ft_eq "three rows, not six" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
fixtures

STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "list, tea 404 body" "$S" list 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback" "$(ft_calls curl)" 0
FORGEJO_TOOL=fj ft_run "list forced to fj" "$S" list 7
ft_eq "exit 69" "$FT_RC" 69

# === total ====================================================================
ft_run "total one issue" "$S" total 7
ft_eq "exit" "$FT_RC" 0
ft_eq "seconds and h-m-s" "$FT_OUT" "$(printf '5460\t1h31m0s')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_run "total, --mine" "$S" total 7 --mine
ft_eq "only ann" "$FT_OUT" "$(printf '360\t0h6m0s')"
ft_run "total, no entries" "$S" total 8
ft_eq "zero" "$FT_OUT" "$(printf '0\t0h0m0s')"
ft_run "total, the whole repo" "$S" total
ft_eq "all pages" "$FT_OUT" "$(printf '2100\t0h35m0s')"
ft_run "total, the whole repo, --mine" "$S" total --mine
ft_eq "only ann" "$FT_OUT" "$(printf '900\t0h15m0s')"
FORGEJO_TOOL=curl ft_run "total, curl" "$S" total 7
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_eq "same total" "$FT_OUT" "$(printf '5460\t1h31m0s')"
rm "$FT_WORK/fix/user.json"
ft_run "total, --mine when the user call fails" "$S" total 7 --mine
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no output" "$FT_OUT" ""
fixtures

# === no tool ==================================================================
ft_tools fj
ft_run "only fj" "$S" total 7
ft_eq "exit 69" "$FT_RC" 69
ft_tools
ft_run "no tools" "$S" total 7
ft_eq "exit 69" "$FT_RC" 69
ft_tools fj tea curl

# === usage ====================================================================
usage_case() {
  ft_run "usage: $*" "$S" "$@"
  ft_eq "exit 64 for: $*" "$FT_RC" 64
}
usage_case
usage_case nope
usage_case add
usage_case add 7
usage_case add x 5m
usage_case add 7 5
usage_case add 7 m5
usage_case add 7 5m1h
usage_case add 7 0m
usage_case add 7 ""
usage_case add 7 5m --mine
usage_case add 7 5m extra
usage_case list x
usage_case list 7 8
usage_case list --bogus
usage_case list 7 --repo
usage_case total x
usage_case total 7 8
FORGEJO_TOOL=bogus ft_run "bogus tool" "$S" total 7
ft_eq "exit 64" "$FT_RC" 64

ft_summary
