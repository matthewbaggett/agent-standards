#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-comment.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-comment.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-comment.sh
BODY="$FT_WORK/body.txt"
printf 'Line one with "quotes".\nLine two.\n' >"$BODY"

reqs() { grep -cF -- "$1" "$FT_WORK/calls.log" || true; }
log() { cat "$FT_WORK/calls.log"; }

fixtures() {
  # The server returns every comment in one answer. It ignores `limit` and `page`.
  # Comment 12 holds a colour code, two bidi isolates, and STYLE() text. The jq call builds them
  # from byte escapes, so the source holds no hidden character.
  ft_fixture 'repos_o_r_issues_7_comments' "$(jq -nc \
    --arg dirty "$(printf '\033[31mred\033[0m \xe2\x81\xa8x\xe2\x81\xa9 STYLE()')" \
    '[{id: 11, user: {login: "ann"}, created_at: "2026-10-04T01:00:00Z", updated_at: "2026-10-05T09:00:00Z", body: "one\ntwo\tthree\r\nfour"},
      {id: 12, user: {login: "bob"}, created_at: "2026-10-04T02:00:00Z", updated_at: "2026-10-04T02:00:00Z", body: $dirty},
      {id: 13, user: {login: "ann"}, created_at: "2026-10-04T03:00:00Z", body: "last"}]')"
  ft_fixture 'repos_o_r_issues_8_comments' '[]'
  ft_fixture 'repos_x_y_issues_7_comments' '[{"id":21,"user":{"login":"zed"},"created_at":"2026-10-04T04:00:00Z","body":"other repo"}]'
  ft_fixture 'PATCH_repos_o_r_issues_comments_555' '{"id":555,"body":"new"}'
  ft_fixture 'DELETE_repos_o_r_issues_comments_555' ''
}

ft_tools fj tea curl
fixtures

# === list =====================================================================
ft_run "list, default" "$S" list 7
ft_eq "exit" "$FT_RC" 0
ft_has "tool line is tea, never fj" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "three rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "one read, no paging" "$(reqs 'REQ GET repos/o/r/issues/7/comments')" 1
ft_eq "first row, newline as \\n and tab as space, edit time last" "$(sed -n 1p <<<"$FT_OUT")" "$(printf '11\tann\t2026-10-04T01:00:00Z\tone\\ntwo three\\nfour\t2026-10-05T09:00:00Z')"
ft_eq "third row, no updated_at falls back to the created time" "$(sed -n 3p <<<"$FT_OUT")" "$(printf '13\tann\t2026-10-04T03:00:00Z\tlast\t2026-10-04T03:00:00Z')"
ft_clean_output "list"
ft_eq "second row is clean" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '12\tbob\t2026-10-04T02:00:00Z\tred x \t2026-10-04T02:00:00Z')"
ft_eq "five columns on every row" "$(awk -F'\t' 'NF != 5' <<<"$FT_OUT" | wc -l | tr -d ' ')" 0
ft_eq "updated column of the edited comment" "$(awk -F'\t' '$1 == 11 { print $5 }' <<<"$FT_OUT")" "2026-10-05T09:00:00Z"
ft_eq "body stays in column 4" "$(awk -F'\t' '$1 == 13 { print $4 }' <<<"$FT_OUT")" "last"

ft_run "list, no comments" "$S" list 8
ft_eq "exit" "$FT_RC" 0
ft_eq "no output" "$FT_OUT" ""

FORGEJO_TOOL=curl ft_run "list, curl" "$S" list 7
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_eq "same rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3
ft_eq "updated column, curl" "$(awk -F'\t' '$1 == 11 { print $5 }' <<<"$FT_OUT")" "2026-10-05T09:00:00Z"

ft_run "list with --repo" "$S" list 7 --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_eq "row" "$FT_OUT" "$(printf '21\tzed\t2026-10-04T04:00:00Z\tother repo\t2026-10-04T04:00:00Z')"

STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "list, tea 404 body" "$S" list 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_TEA_FAIL=1 ft_run "list, tea fails" "$S" list 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "the picked tool answers alone" "$(ft_calls curl)" 0
FORGEJO_TOOL=fj ft_run "list forced to fj" "$S" list 7
ft_eq "exit 69" "$FT_RC" 69

# === edit =====================================================================
ft_run "edit, default" "$S" edit 555 --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "body is kept" "$(log | grep '^REQ PATCH repos/o/r/issues/comments/555 ' | cut -d' ' -f4- | jq -r .body | ft_untrace)" "$(cat "$BODY")"
FORGEJO_TOOL=curl ft_run "edit, curl" "$S" edit 555 --body-file "$BODY"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "method" "$(log)" "-X PATCH"
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "edit, comment not found" "$S" edit 999 --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
STUB_TEA_FAIL=1 ft_run "edit, tea fails" "$S" edit 555 --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed write" "$(ft_calls curl)" 0
FORGEJO_TOOL=fj ft_run "edit forced to fj" "$S" edit 555 --body-file "$BODY"
ft_eq "exit 69" "$FT_RC" 69

# === delete ===================================================================
ft_run "delete, default" "$S" delete 555
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_has "request" "$(log)" "REQ DELETE repos/o/r/issues/comments/555"
FORGEJO_TOOL=curl ft_run "delete, curl" "$S" delete 555
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "delete, comment not found" "$S" delete 999
ft_eq "exit 1" "$FT_RC" 1
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "delete, curl fails" "$S" delete 555
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no ok" "$FT_OUT" ""

# === no tool ==================================================================
ft_tools fj
ft_run "only fj" "$S" delete 555
ft_eq "exit 69" "$FT_RC" 69
ft_tools
ft_run "no tools" "$S" delete 555
ft_eq "exit 69" "$FT_RC" 69
ft_tools fj tea curl

# === usage ====================================================================
usage_case() {
  ft_run "usage: $*" "$S" "$@"
  ft_eq "exit 64 for: $*" "$FT_RC" 64
}
usage_case
usage_case nope
usage_case list
usage_case list x
usage_case list 7 8
usage_case list 7 --bogus
usage_case list 7 --body-file "$BODY"
usage_case edit 555
usage_case edit x --body-file "$BODY"
usage_case delete
usage_case delete 555 --body-file "$BODY"
: >"$FT_WORK/empty.txt"
usage_case edit 555 --body-file "$FT_WORK/empty.txt"
usage_case edit 555 --body-file "$FT_WORK/missing.txt"
FORGEJO_TOOL=bogus ft_run "bogus tool" "$S" delete 555
ft_eq "exit 64" "$FT_RC" 64

# === lint =====================================================================
# `edit` lints its body before any tool runs. `list` and `delete` send no text, so they don't
# lint. The stub linter sits where the script looks for the real one. See ft_linter.
LB="$FT_WORK/lintbody.txt"
printf 'Original text.\n' >"$LB"

ft_run "lint clean: edit sends" "$S" edit 555 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the body" "$(cat "$FT_WORK/linted.log")" "Original text."
ft_run "list and delete don't lint" "$S" delete 555
ft_eq "exit" "$FT_RC" 0
ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""

export STUB_LINT=finding
ft_run "lint finding: edit" "$S" edit 555 --body-file "$LB"
ft_eq "exit 65" "$FT_RC" 65
ft_eq "no stdout" "$FT_OUT" ""
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
ft_has "findings reach stderr" "$FT_ERR" "stub finding"
export STUB_LINT=broken
ft_run "lint broken: edit" "$S" edit 555 --body-file "$LB"
ft_eq "exit 69" "$FT_RC" 69
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
unset STUB_LINT
ft_linter missing
ft_run "lint missing: edit" "$S" edit 555 --body-file "$LB"
ft_eq "exit 69" "$FT_RC" 69
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
ft_linter noexec
ft_run "lint not executable: edit" "$S" edit 555 --body-file "$LB"
ft_eq "exit 69" "$FT_RC" 69
ft_linter clean

# A comment that is one exact claim line skips the lint (issue 217). The cases are in forgejo-test-lib.sh.
ft_claim_cases "$S" edit 555
printf "%s\n" "$FT_CLAIM_LINE" >"$FT_CLAIM_FILE"
STUB_LINT=finding ft_run "claim line: the sent body is the claim line" "$S" edit 555 --body-file "$FT_CLAIM_FILE"
ft_eq "exit" "$FT_RC" 0
ft_eq "the sent body is the claim line" "$(log | grep '^REQ PATCH repos/o/r/issues/comments/555 ' | cut -d' ' -f4- | jq -r .body)" "$FT_CLAIM_LINE"

# A change to the file after the lint is not what goes out.
STUB_LINT_MUTATE="$LB" ft_run "the file changes during the lint" "$S" edit 555 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_eq "the original file did change" "$(tail -n1 "$LB")" "TAMPERED"
ft_eq "the sent body is the linted text" "$(log | grep '^REQ PATCH repos/o/r/issues/comments/555 ' | cut -d' ' -f4- | jq -r .body | ft_untrace)" "Original text."
printf 'Original text.\n' >"$LB"

ft_summary
