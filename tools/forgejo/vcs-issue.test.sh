#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-issue.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-issue.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-issue.sh
BODY="$FT_WORK/body.txt"
printf 'Line one with "quotes".\nLine two.\n' >"$BODY"

# The text of `fj issue create`: bidi isolates around each value.
FJ_CREATED=$'created issue #\xe2\x81\xa842\xe2\x81\xa9: \xe2\x81\xa8New title\xe2\x81\xa9'

# Count the logged API requests that match a fixed string.
reqs() { grep -cF -- "$1" "$FT_WORK/calls.log" || true; }
log() { cat "$FT_WORK/calls.log"; }

fixtures() {
  ft_fixture 'POST_repos_o_r_issues' '{"number":42,"html_url":"https://git.grey.ooo/o/r/issues/42"}'
  ft_fixture 'POST_repos_x_y_issues' '{"number":43,"html_url":"https://git.grey.ooo/x/y/issues/43"}'
  ft_fixture 'PATCH_repos_o_r_issues_7' '{"number":7,"state":"open"}'
  ft_fixture 'POST_repos_o_r_issues_7_comments' '{"id":555,"html_url":"https://git.grey.ooo/o/r/issues/7#issuecomment-555"}'
  ft_fixture 'repos_o_r_labels_limit_50_page_1' '[{"id":3,"name":"bug"},{"id":4,"name":"⏳in-progress"}]'
  ft_fixture 'repos_o_r_labels_limit_50_page_2' '[]'
  ft_fixture 'POST_repos_o_r_issues_7_labels' '[{"id":3,"name":"bug"}]'
  ft_fixture 'DELETE_repos_o_r_issues_7_labels_4' ''
  ft_fixture 'repos_o_r_milestones_state_all_limit_50_page_1' '[{"id":9,"title":"v1"},{"id":10,"title":"v2"}]'
  ft_fixture 'repos_o_r_milestones_state_all_limit_50_page_2' '[]'
}

ft_tools fj tea curl
fixtures

# === create ===================================================================
STUB_FJ_OUT="$FJ_CREATED" ft_run "create, fj first" "$S" create "New title" --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "index and url" "$FT_OUT" "$(printf '42\thttps://git.grey.ooo/o/r/issues/42')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj got the title and the staged copy" "$(log)" "fj issue create New title --body-file "
ft_has "fj got a copy of the body" "$(log)" "/body.txt"
ft_lacks "not the original path" "$(log)" "$BODY"
ft_clean_output "create, fj"
ft_eq "no API call" "$(reqs REQ)" 0

STUB_FJ_OUT="nothing useful" ft_run "create, fj prints no number" "$S" create "New title" --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1
STUB_FJ_RC=1 STUB_FJ_OUT="Error: boom" ft_run "create, fj fails" "$S" create "New title" --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed write" "$(reqs REQ)" 0

FORGEJO_TOOL=tea ft_run "create, tea" "$S" create "New title" --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "index and url" "$FT_OUT" "$(printf '42\thttps://git.grey.ooo/o/r/issues/42')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "request body keeps the text" "$(log | grep '^REQ POST repos/o/r/issues ' | cut -d' ' -f4- | jq -r .body | ft_untrace)" "$(cat "$BODY")"
ft_eq "request body title" "$(log | grep '^REQ POST repos/o/r/issues ' | cut -d' ' -f4- | jq -r .title)" "New title"

FORGEJO_TOOL=curl ft_run "create, curl" "$S" create "New title" --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_has "url" "$(log)" "https://git.grey.ooo/api/v1/repos/o/r/issues"

ft_run "create with --repo skips fj" "$S" create "New title" --body-file "$BODY" --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "number" "$(cut -f1 <<<"$FT_OUT")" 43
FORGEJO_TOOL=fj ft_run "create with --repo forced to fj" "$S" create "New title" --body-file "$BODY" --repo x/y
ft_eq "exit 69" "$FT_RC" 69

STUB_TEA_FAIL=1 FORGEJO_TOOL=tea ft_run "create, tea fails" "$S" create "T" --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no output" "$FT_OUT" ""
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "create, tea 404 body" "$S" create "T" --body-file "$BODY"
ft_eq "tea's 404 body is a failure" "$FT_RC" 1
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "create, curl fails" "$S" create "T" --body-file "$BODY"
ft_eq "exit 1" "$FT_RC" 1

# === edit =====================================================================
ft_run "edit title, fj" "$S" edit 7 --title "A new title"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj call" "$(log)" "fj issue edit 7 title A new title"

FORGEJO_TOOL=tea ft_run "edit title, tea" "$S" edit 7 --title "A new title"
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/issues/7 {"title":"A new title"}'

ft_run "edit milestone by title" "$S" edit 7 --milestone v2
ft_eq "exit" "$FT_RC" 0
ft_has "fj can't set a milestone, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_has "milestone id" "$(log)" 'REQ PATCH repos/o/r/issues/7 {"milestone":10}'
ft_run "edit milestone by id and title together" "$S" edit 7 --milestone 9 --title "T2"
ft_has "both fields" "$(log)" 'REQ PATCH repos/o/r/issues/7 {"title":"T2","milestone":9}'
ft_run "edit, clear the milestone" "$S" edit 7 --milestone none
ft_has "milestone 0" "$(log)" '{"milestone":0}'
ft_run "edit, unknown milestone" "$S" edit 7 --milestone nope
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no PATCH" "$(reqs 'REQ PATCH')" 0
FORGEJO_TOOL=fj ft_run "edit milestone forced to fj" "$S" edit 7 --milestone v2
ft_eq "exit 69" "$FT_RC" 69
FORGEJO_TOOL=curl ft_run "edit milestone, curl" "$S" edit 7 --milestone v1
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "milestone id" "$(log)" '{"milestone":9}'

# edit --body-file rewrites the body. fj takes the text on the command line, so tea or curl.
ft_run "edit body, tea first" "$S" edit 7 --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "fj can't read a file for a body, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_eq "fj not called" "$(ft_calls fj)" 0
ft_has "the body is the whole file, with the text first" "$(log)" 'REQ PATCH repos/o/r/issues/7 {"body":"Line one with \"quotes\".\nLine two.\n\n<!-- trace skill=? step=? session='
ft_has "the trace line ends the body" "$(log)" ' -->\n"}'
ft_lacks "no title in a body-only edit" "$(log)" '"title"'
FORGEJO_TOOL=curl ft_run "edit body, curl" "$S" edit 7 --body-file "$BODY"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "curl body" "$(log)" 'Line two.\n\n<!-- trace '
FORGEJO_TOOL=fj ft_run "edit body forced to fj" "$S" edit 7 --body-file "$BODY"
ft_eq "exit 69" "$FT_RC" 69
ft_run "edit title and body together" "$S" edit 7 --title "T3" --body-file "$BODY"
ft_has "both fields" "$(log)" '{"title":"T3","body":"Line one'
ft_run "edit body, tea fails" "$S" edit 7 --body-file "$BODY" --repo x/y
ft_eq "exit 1 with no fixture for x/y" "$FT_RC" 1
ft_eq "a failed write makes one attempt" "$(reqs 'REQ PATCH')" 1

# === label ====================================================================
ft_run "label, fj" "$S" label 7 --add bug --add "needs review" --rm old
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj add" "$(log)" "fj issue edit 7 labels --add bug"
ft_has "fj second add" "$(log)" "fj issue edit 7 labels --add needs review"
ft_has "fj rm" "$(log)" "fj issue edit 7 labels --rm old"

STUB_FJ_OUT="'nonexistent' doesn't exist" ft_run "label, fj says missing with exit 0" "$S" label 7 --add nonexistent
ft_eq "a missing label is a failure" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok

FORGEJO_TOOL=tea ft_run "label, tea" "$S" label 7 --add bug --rm "⏳in-progress"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "add by id" "$(log)" 'REQ POST repos/o/r/issues/7/labels {"labels":[3]}'
ft_has "rm by id" "$(log)" 'REQ DELETE repos/o/r/issues/7/labels/4'
FORGEJO_TOOL=curl ft_run "label, curl" "$S" label 7 --add bug
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
FORGEJO_TOOL=tea ft_run "label, unknown name" "$S" label 7 --add bug --add nope
ft_eq "exit 1" "$FT_RC" 1
ft_eq "a bad name changes nothing" "$(reqs 'REQ POST')" 0

# === close ====================================================================
ft_run "close, fj" "$S" close 7
ft_eq "ok" "$FT_OUT" ok
ft_has "fj call" "$(log)" "fj issue close 7"
FORGEJO_TOOL=tea ft_run "close, tea" "$S" close 7
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/issues/7 {"state":"closed"}'
FORGEJO_TOOL=curl ft_run "close, curl" "$S" close 7
ft_eq "ok" "$FT_OUT" ok
STUB_FJ_RC=1 ft_run "close, fj fails" "$S" close 7
ft_eq "exit 1" "$FT_RC" 1

# === comment ==================================================================
ft_run "comment, default" "$S" comment 7 --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "id and url" "$FT_OUT" "$(printf '555\thttps://git.grey.ooo/o/r/issues/7#issuecomment-555')"
ft_has "fj prints no comment id, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_eq "body is kept" "$(log | grep '^REQ POST repos/o/r/issues/7/comments ' | cut -d' ' -f4- | jq -r .body | ft_untrace)" "$(cat "$BODY")"
ft_run "comment, --trace names the skill and step" "$S" comment 7 --body-file "$BODY" --trace failure-triage:2
ft_has "the marker carries the skill and the step" "$(log | grep '^REQ POST repos/o/r/issues/7/comments ' | tail -n1 | cut -d' ' -f4- | jq -r .body | grep -v "^\$" | tail -n 1)" "<!-- trace skill=failure-triage step=2 session="
FORGEJO_TRACE=weekly:5 ft_run "comment, \$FORGEJO_TRACE is the fallback" "$S" comment 7 --body-file "$BODY"
ft_has "the fallback names the skill" "$(log | grep '^REQ POST repos/o/r/issues/7/comments ' | tail -n1 | cut -d' ' -f4- | jq -r .body | grep -v "^\$" | tail -n 1)" "skill=weekly step=5 "
FORGEJO_TOOL=curl ft_run "comment, curl" "$S" comment 7 --body-file "$BODY"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
FORGEJO_TOOL=fj ft_run "comment forced to fj" "$S" comment 7 --body-file "$BODY"
ft_eq "exit 69" "$FT_RC" 69

# === no tool ==================================================================
ft_tools
ft_run "no tools" "$S" close 7
ft_eq "exit 69" "$FT_RC" 69
ft_tools fj tea curl

# === usage ====================================================================
usage_case() {
  ft_run "usage: $*" "$S" "$@"
  ft_eq "exit 64 for: $*" "$FT_RC" 64
}
usage_case
usage_case nope
usage_case create
usage_case create "T"
usage_case create "T" "U" --body-file "$BODY"
usage_case edit 7
usage_case edit x --title T
usage_case label 7
usage_case label x --add bug
usage_case close
usage_case close 7 --title T
usage_case close 7 --body-file "$BODY"
usage_case label 7 --add bug --body-file "$BODY"
usage_case comment 7
usage_case comment x --body-file "$BODY"
usage_case comment 7 --body-file "$BODY" --bogus
: >"$FT_WORK/empty.txt"
usage_case comment 7 --body-file "$FT_WORK/empty.txt"
usage_case comment 7 --body-file "$FT_WORK/missing.txt"
FORGEJO_TOOL=bogus ft_run "bogus tool" "$S" close 7
ft_eq "exit 64" "$FT_RC" 64

# === lint =====================================================================
# Every title, body, and comment is linted before any tool runs. The stub linter sits where the
# script looks for the real one. See ft_linter in forgejo-test-lib.sh.
LB="$FT_WORK/lintbody.txt"
printf 'Original text.\n' >"$LB"
req_body() { log | grep -F -- "$1" | head -n1 | cut -d' ' -f4-; }

ft_run "lint clean: comment sends" "$S" comment 7 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the body" "$(cat "$FT_WORK/linted.log")" "Original text."
FORGEJO_TOOL=tea ft_run "lint clean: create lints the title and the body" "$S" create "Lint me" --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the title" "$(cat "$FT_WORK/linted.log")" "Lint me"
ft_has "linter read the body" "$(cat "$FT_WORK/linted.log")" "Original text."

# A finding stops each text-sending verb before any tool call.
lint_blocked() {
  ft_run "lint: $*" "$S" "$@"
  ft_eq "exit 65 for: $*" "$FT_RC" 65
  ft_eq "no stdout for: $*" "$FT_OUT" ""
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
export STUB_LINT=finding
lint_blocked create "T" --body-file "$LB"
lint_blocked edit 7 --title "T"
lint_blocked comment 7 --body-file "$LB"
ft_has "findings reach stderr" "$FT_ERR" "stub finding"
unset STUB_LINT

# A linter that can't run stops the write too. This is the fail-closed rule.
lint_unavailable() {
  ft_run "lint unavailable: $*" "$S" "$@"
  ft_eq "exit 69 for: $*" "$FT_RC" 69
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
export STUB_LINT=broken
lint_unavailable comment 7 --body-file "$LB"
lint_unavailable create "T" --body-file "$LB"
unset STUB_LINT
ft_linter missing
lint_unavailable comment 7 --body-file "$LB"
lint_unavailable edit 7 --title "T"
ft_linter noexec
lint_unavailable comment 7 --body-file "$LB"
ft_linter clean

# A comment that is one exact claim line skips the lint (issue 217). The cases are in forgejo-test-lib.sh.
ft_claim_cases "$S" comment 7
printf "%s\n" "$FT_CLAIM_LINE" >"$FT_CLAIM_FILE"
STUB_LINT=finding ft_run "claim line: the sent body is the claim line" "$S" comment 7 --body-file "$FT_CLAIM_FILE"
ft_eq "exit" "$FT_RC" 0
ft_eq "the sent body is the claim line" "$(req_body 'REQ POST repos/o/r/issues/7/comments ' | jq -r .body)" "$FT_CLAIM_LINE"
FORGEJO_TOOL=tea ft_run "an issue body that is a claim line is still linted" "$S" create "T" --body-file "$FT_CLAIM_FILE"
ft_has "linter read the body" "$(cat "$FT_WORK/linted.log")" "claim"

# A fake linter on PATH is ignored. The real path decides.
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\necho fake >>"$FT_WORK/fake.log"\nexit 1\n' >"$FT_WORK/bin/lint-prose.sh"
chmod +x "$FT_WORK/bin/lint-prose.sh"
ft_run "a fake linter on PATH is ignored" "$S" comment 7 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_eq "the fake never ran" "$([ -e "$FT_WORK/fake.log" ] && echo ran || echo no)" no
rm -f "$FT_WORK/bin/lint-prose.sh"

# A change to the file after the lint is not what goes out.
STUB_LINT_MUTATE="$LB" ft_run "the file changes during the lint" "$S" comment 7 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_eq "the original file did change" "$(tail -n1 "$LB")" "TAMPERED"
ft_eq "the sent body is the linted text" "$(req_body 'REQ POST repos/o/r/issues/7/comments ' | jq -r .body | ft_untrace)" "Original text."
ft_eq "the linted text is the sent text" "$(sed -n '2p' "$FT_WORK/linted.log")" "Original text."
printf 'Original text.\n' >"$LB"

# The body of an edit gets the same read-once lint.
STUB_LINT_MUTATE="$LB" ft_run "edit body: the file changes during the lint" "$S" edit 7 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_eq "the original file did change" "$(tail -n1 "$LB")" "TAMPERED"
ft_eq "the sent body is the linted text" "$(req_body 'REQ PATCH repos/o/r/issues/7 ' | jq -r .body | ft_untrace)" "Original text."
ft_eq "the linted text is the sent text" "$(sed -n '2p' "$FT_WORK/linted.log")" "Original text."
printf 'Original text.\n' >"$LB"
STUB_LINT=finding ft_run "edit body: a finding" "$S" edit 7 --body-file "$LB"
ft_eq "exit 65" "$FT_RC" 65
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
STUB_LINT=broken ft_run "edit body: a broken linter" "$S" edit 7 --body-file "$LB"
ft_eq "exit 69" "$FT_RC" 69
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
FORGEJO_TOOL=tea ft_run "edit body: a claim line body is still linted" "$S" edit 7 --body-file "$FT_CLAIM_FILE"
ft_has "linter read it" "$(cat "$FT_WORK/linted.log")" "claim"

# No variable that the script reads turns the lint off.
for kv in FORGEJO_LINT=off FORGEJO_NO_LINT=1 FORGEJO_SKIP_LINT=1 SKIP_LINT=1 NO_LINT=1 FORGEJO_LINTER=/bin/true LINTER=/bin/true FORGEJO_TEST=1 CI=1; do
  export "${kv%%=*}=${kv#*=}"
  STUB_LINT=finding ft_run "no off switch: $kv" "$S" comment 7 --body-file "$LB"
  ft_eq "still blocked with $kv" "$FT_RC" 65
  ft_eq "nothing sent with $kv" "$(reqs REQ)" 0
  unset "${kv%%=*}"
done

ft_summary
