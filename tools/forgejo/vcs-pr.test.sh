#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-pr.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-pr.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-pr.sh
BODY="$FT_WORK/body.txt"
printf 'Line one with "quotes".\nLine two.\n' >"$BODY"

# The text of `fj pr create`: bidi isolates around each value.
FJ_CREATED=$'created pull request #\xe2\x81\xa842\xe2\x81\xa9: \xe2\x81\xa8New title\xe2\x81\xa9'

reqs() { grep -cF -- "$1" "$FT_WORK/calls.log" || true; }
log() { cat "$FT_WORK/calls.log"; }
# The JSON body of the first logged request that starts with a fixed string.
req_body() { log | grep -F -- "$1" | head -n1 | cut -d' ' -f4-; }

fixtures() {
  ft_fixture 'repos_o_r' '{"default_branch":"main"}'
  ft_fixture 'POST_repos_o_r_pulls' '{"number":42,"html_url":"https://git.grey.ooo/o/r/pulls/42"}'
  ft_fixture 'POST_repos_x_y_pulls' '{"number":43,"html_url":"https://git.grey.ooo/x/y/pulls/43"}'
  ft_fixture 'repos_x_y' '{"default_branch":"trunk"}'
  ft_fixture 'PATCH_repos_o_r_pulls_7' '{"number":7,"state":"open"}'
  ft_fixture 'repos_o_r_pulls_7' '{"number":7,"title":"WIP: Fix the thing"}'
  ft_fixture 'repos_o_r_pulls_8' '{"number":8,"title":"Fix the thing"}'
  ft_fixture 'PATCH_repos_o_r_pulls_8' '{"number":8,"state":"open"}'
  ft_fixture 'POST_repos_o_r_pulls_7_merge' ''
  ft_fixture 'POST_repos_o_r_pulls_20_merge' ''
  ft_fixture 'repos_o_r_pulls_20' '{"number":20,"title":"Done","merged":true}'
  ft_fixture 'POST_repos_o_r_pulls_21_merge' ''
  ft_fixture 'repos_o_r_pulls_21' '{"number":21,"title":"WIP: Draft","merged":false}'
  ft_fixture 'POST_repos_o_r_issues_7_comments' '{"id":555,"html_url":"https://git.grey.ooo/o/r/pulls/7#issuecomment-555"}'
}

ft_tools fj tea curl
fixtures

# === create ===================================================================
STUB_FJ_OUT="$FJ_CREATED" ft_run "create, fj first" "$S" create "New title" --body-file "$BODY" --head feat/x
ft_eq "exit" "$FT_RC" 0
ft_eq "index and url" "$FT_OUT" "$(printf '42\thttps://git.grey.ooo/o/r/pulls/42')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj got title and head" "$(log)" "fj pr create New title --head feat/x --body-file "
ft_has "fj got the staged copy, not the original" "$(log)" "/body.txt"
ft_lacks "not the original path" "$(log)" "$BODY"
ft_clean_output "create, fj"
ft_eq "no API call" "$(reqs REQ)" 0

STUB_FJ_OUT="$FJ_CREATED" ft_run "create, fj, base and draft" "$S" create "New title" --body-file "$BODY" --head feat/x --base dev --draft
ft_has "draft prefix" "$(log)" "fj pr create WIP: New title --head feat/x --body-file "
ft_has "base" "$(log)" "/body.txt --base dev"

STUB_FJ_OUT="nothing useful" ft_run "create, fj prints no number" "$S" create "New title" --body-file "$BODY" --head feat/x
ft_eq "exit 1" "$FT_RC" 1
STUB_FJ_RC=1 STUB_FJ_OUT="Error: boom" ft_run "create, fj fails" "$S" create "New title" --body-file "$BODY" --head feat/x
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed write" "$(reqs REQ)" 0

FORGEJO_TOOL=tea ft_run "create, tea" "$S" create "New title" --body-file "$BODY" --head feat/x
ft_eq "exit" "$FT_RC" 0
ft_eq "index and url" "$FT_OUT" "$(printf '42\thttps://git.grey.ooo/o/r/pulls/42')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "title" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .title)" "New title"
ft_eq "body keeps the text" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .body | ft_untrace)" "$(cat "$BODY")"
ft_eq "head" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .head)" "feat/x"
ft_eq "base from the default branch" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .base)" "main"

FORGEJO_TOOL=tea ft_run "create, tea, draft with base" "$S" create "New title" --body-file "$BODY" --head feat/x --base dev --draft
ft_eq "draft title" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .title)" "WIP: New title"
ft_eq "base" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .base)" "dev"
ft_eq "no default-branch read" "$(reqs 'REQ GET')" 0

git -C "$FT_WORK/repo" checkout -q -b feat/current
FORGEJO_TOOL=curl ft_run "create, curl, head from the current branch" "$S" create "New title" --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_has "url" "$(log)" "https://git.grey.ooo/api/v1/repos/o/r/pulls"
ft_eq "head" "$(req_body 'REQ POST repos/o/r/pulls ' | jq -r .head)" "feat/current"

ft_run "create with --repo skips fj" "$S" create "New title" --body-file "$BODY" --head h --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "number" "$(cut -f1 <<<"$FT_OUT")" 43
ft_eq "base of the other repo" "$(req_body 'REQ POST repos/x/y/pulls ' | jq -r .base)" "trunk"
FORGEJO_TOOL=fj ft_run "create with --repo forced to fj" "$S" create "New title" --body-file "$BODY" --head h --repo x/y
ft_eq "exit 69" "$FT_RC" 69

STUB_TEA_FAIL=1 FORGEJO_TOOL=tea ft_run "create, tea fails" "$S" create "T" --body-file "$BODY" --head h --base main
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no output" "$FT_OUT" ""
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "create, tea 404 body" "$S" create "T" --body-file "$BODY" --head h --base main
ft_eq "tea's 404 body is a failure" "$FT_RC" 1
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "create, curl fails" "$S" create "T" --body-file "$BODY" --head h --base main
ft_eq "exit 1" "$FT_RC" 1

# === edit =====================================================================
ft_run "edit title, fj" "$S" edit 7 --title "A new title"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj call" "$(log)" "fj pr edit 7 title A new title"

FORGEJO_TOOL=tea ft_run "edit title, tea" "$S" edit 7 --title "A new title"
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/pulls/7 {"title":"A new title"}'

ft_run "edit body" "$S" edit 7 --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_has "fj can't read a body file, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_eq "body keeps the text" "$(req_body 'REQ PATCH repos/o/r/pulls/7 ' | jq -r .body | ft_untrace)" "$(cat "$BODY")"
ft_eq "no title field" "$(req_body 'REQ PATCH repos/o/r/pulls/7 ' | jq 'has("title")')" false
ft_run "edit title and body" "$S" edit 7 --title T2 --body-file "$BODY"
ft_eq "both fields" "$(req_body 'REQ PATCH repos/o/r/pulls/7 ' | jq -c '[.title, (.body | length > 0)]')" '["T2",true]'
FORGEJO_TOOL=fj ft_run "edit body forced to fj" "$S" edit 7 --body-file "$BODY"
ft_eq "exit 69" "$FT_RC" 69
FORGEJO_TOOL=curl ft_run "edit body, curl" "$S" edit 7 --body-file "$BODY"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"

ft_run "edit base only" "$S" edit 7 --base develop
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "fj has no base verb, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/pulls/7 {"base":"develop"}'
ft_run "edit base with title and body" "$S" edit 7 --title T3 --body-file "$BODY" --base develop
ft_eq "all three fields" "$(req_body 'REQ PATCH repos/o/r/pulls/7 ' | jq -c '[.title, (.body | length > 0), .base]')" '["T3",true,"develop"]'
FORGEJO_TOOL=fj ft_run "edit base forced to fj" "$S" edit 7 --base develop
ft_eq "exit 69" "$FT_RC" 69

# === ready and draft ==========================================================
ft_run "ready removes the prefix" "$S" ready 7
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "fj has no read, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_has "new title" "$(log)" 'REQ PATCH repos/o/r/pulls/7 {"title":"Fix the thing"}'
ft_run "ready on a ready PR changes nothing" "$S" ready 8
ft_eq "ok" "$FT_OUT" ok
ft_eq "no PATCH" "$(reqs 'REQ PATCH')" 0
ft_run "draft adds the prefix" "$S" draft 8
ft_has "new title" "$(log)" 'REQ PATCH repos/o/r/pulls/8 {"title":"WIP: Fix the thing"}'
ft_run "draft on a draft changes nothing" "$S" draft 7
ft_eq "no PATCH" "$(reqs 'REQ PATCH')" 0
ft_fixture 'repos_o_r_pulls_9' '{"number":9,"title":"[WIP] Old style"}'
ft_fixture 'PATCH_repos_o_r_pulls_9' '{"number":9}'
ft_run "ready removes an old-style prefix" "$S" ready 9
ft_has "new title" "$(log)" 'REQ PATCH repos/o/r/pulls/9 {"title":"Old style"}'
FORGEJO_TOOL=curl ft_run "ready, curl" "$S" ready 7
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "new title" "$(log)" '{"title":"Fix the thing"}'
FORGEJO_TOOL=fj ft_run "ready forced to fj" "$S" ready 7
ft_eq "exit 69" "$FT_RC" 69
ft_run "ready, pull request not found" "$S" ready 99
ft_eq "exit 1" "$FT_RC" 1

# === rebase ===================================================================
# Renovate's body. The box is the only thing that may change, and nothing is linted.
RENO_BODY=$'Update dep.\n\n---\n\n - [ ] <!-- rebase-check -->If you want to rebase/retry this PR, check this box\n\n---\nA long, hard-to-read line that the readability lint would refuse, notwithstanding its intentions.'
ft_fixture 'repos_o_r_pulls_30' "$(jq -nc --arg b "$RENO_BODY" '{number:30,title:"Update dep",body:$b}')"
ft_fixture 'PATCH_repos_o_r_pulls_30' '{"number":30}'
ft_fixture 'repos_o_r_pulls_31' "$(jq -nc --arg b "${RENO_BODY/\[ \]/[x]}" '{number:31,title:"Update dep",body:$b}')"
ft_fixture 'repos_o_r_pulls_32' '{"number":32,"title":"Human PR","body":"- [ ] a task"}'
ft_run "rebase ticks the box" "$S" rebase 30
ft_eq "exit 0" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_eq "only the box changed" "$(req_body 'REQ PATCH repos/o/r/pulls/30 ' | jq -j .body)" "${RENO_BODY/\[ \]/[x]}"
ft_eq "nothing linted" "$(wc -l <"$FT_WORK/linted.log" | tr -d ' ')" 0
FORGEJO_TOOL=curl ft_run "rebase, curl" "$S" rebase 30
ft_eq "exit 0" "$FT_RC" 0
ft_run "rebase on a ticked box" "$S" rebase 31
ft_eq "already" "$FT_OUT" already
ft_eq "no PATCH" "$(reqs 'REQ PATCH')" 0
ft_run "rebase with no box" "$S" rebase 32
ft_eq "exit 1" "$FT_RC" 1
ft_has "says why" "$FT_ERR" "has no rebase box"
ft_eq "no PATCH" "$(reqs 'REQ PATCH')" 0
FORGEJO_TOOL=fj ft_run "rebase forced to fj" "$S" rebase 30
ft_eq "exit 69" "$FT_RC" 69

# === close ====================================================================
ft_run "close, fj" "$S" close 7
ft_eq "ok" "$FT_OUT" ok
ft_has "fj call" "$(log)" "fj pr close 7"
FORGEJO_TOOL=tea ft_run "close, tea" "$S" close 7
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/pulls/7 {"state":"closed"}'
FORGEJO_TOOL=curl ft_run "close, curl" "$S" close 7
ft_eq "ok" "$FT_OUT" ok
STUB_FJ_RC=1 ft_run "close, fj fails" "$S" close 7
ft_eq "exit 1" "$FT_RC" 1

# === merge ====================================================================
ft_run "merge, fj, default method" "$S" merge 7
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=fj"
ft_has "fj call" "$(log)" "fj pr merge 7 --method merge"
ft_run "merge, fj, squash and delete" "$S" merge 7 --method squash --delete-branch
ft_has "fj call" "$(log)" "fj pr merge 7 --method squash --delete"
FORGEJO_TOOL=tea ft_run "merge, tea" "$S" merge 20 --method rebase
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ POST repos/o/r/pulls/20/merge {"Do":"rebase"}'
FORGEJO_TOOL=curl ft_run "merge, curl, delete" "$S" merge 20 --delete-branch
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "request" "$(log)" '{"Do":"merge","delete_branch_after_merge":true}'
FORGEJO_TOOL=tea ft_run "merge, answered but not merged" "$S" merge 21
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "merge, tea 404 body" "$S" merge 7
ft_eq "a refused merge is a failure" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "merge, curl fails" "$S" merge 7
ft_eq "exit 1" "$FT_RC" 1
STUB_FJ_RC=1 STUB_FJ_OUT="Error: not mergeable" ft_run "merge, fj fails" "$S" merge 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed merge" "$(reqs 'REQ POST')" 0
ft_has "fj text reaches stderr" "$FT_ERR" "the server said: Error: not mergeable"

# A refused merge prints the message of the server. The fixture is an error body, as the server
# gives it. Pull request 22 has its head commit on the base branch already.
ft_fixture 'POST_repos_o_r_pulls_22_merge' '{"message":"nothing to merge, the head is on the base","url":"https://git.grey.ooo/api/swagger"}'
ft_fixture 'repos_o_r_pulls_22' '{"number":22,"title":"Stacked","merged":false,"base":{"ref":"main"},"head":{"sha":"abcdef0123456789"},"merge_base":"abcdef0123456789"}'
ft_fixture 'POST_repos_o_r_pulls_23_merge' '{"message":"the review is blocking","url":"https://git.grey.ooo/api/swagger"}'
ft_fixture 'repos_o_r_pulls_23' '{"number":23,"title":"Open work","merged":false,"base":{"ref":"main"},"head":{"sha":"1111111111"},"merge_base":"2222222222"}'
for t in tea curl; do
  FORGEJO_TOOL=$t ft_run "merge refused, $t, head already on base" "$S" merge 22
  ft_eq "exit 1 ($t)" "$FT_RC" 1
  ft_eq "no stdout ($t)" "$FT_OUT" ""
  ft_has "server message ($t)" "$FT_ERR" "the server said: nothing to merge, the head is on the base"
  ft_has "ancestor note ($t)" "$FT_ERR" "head commit abcdef0123 is already on main"
  FORGEJO_TOOL=$t ft_run "merge refused, $t, head not on base" "$S" merge 23
  ft_eq "exit 1 ($t, not on base)" "$FT_RC" 1
  ft_has "server message ($t, not on base)" "$FT_ERR" "the server said: the review is blocking"
  ft_lacks "no ancestor note ($t)" "$FT_ERR" "already on"
done
FORGEJO_TOOL=curl ft_run "merge refused, curl sends fail-with-body" "$S" merge 23
ft_has "curl keeps the error body" "$(log)" "--fail-with-body"
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "merge fails with no body" "$S" merge 7
ft_has "says there is no reason" "$FT_ERR" "the server gave no reason"

# === comment ==================================================================
ft_run "comment, default" "$S" comment 7 --body-file "$BODY"
ft_eq "exit" "$FT_RC" 0
ft_eq "id and url" "$FT_OUT" "$(printf '555\thttps://git.grey.ooo/o/r/pulls/7#issuecomment-555')"
ft_has "fj prints no comment id, so tea" "$FT_ERR" "forgejo: tool=tea"
ft_eq "body is kept" "$(req_body 'REQ POST repos/o/r/issues/7/comments ' | jq -r .body | ft_untrace)" "$(cat "$BODY")"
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
usage_case create "T" --body-file "$BODY" --method squash
usage_case edit 7
usage_case edit x --title T
usage_case edit 7 --draft
usage_case ready
usage_case ready x
usage_case ready 7 --title T
usage_case draft 7 extra
usage_case close
usage_case rebase
usage_case rebase x
usage_case rebase 30 --body-file "$BODY"
usage_case close 7 --title T
usage_case merge
usage_case merge 7 --method bogus
usage_case merge 7 --base main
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
fixtures

ft_run "lint clean: comment sends" "$S" comment 7 --body-file "$LB"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the body" "$(cat "$FT_WORK/linted.log")" "Original text."
FORGEJO_TOOL=tea ft_run "lint clean: create lints the title and the body" "$S" create "Lint me" --body-file "$LB" --head h --base main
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
lint_blocked create "T" --body-file "$LB" --head h
lint_blocked edit 7 --title "T"
lint_blocked edit 7 --body-file "$LB"
lint_blocked comment 7 --body-file "$LB"
ft_has "findings reach stderr" "$FT_ERR" "stub finding"
lint_blocked edit 7 --title "T"
ft_has "a title finding names the title" "$FT_ERR" "In the title:"
ft_has "a title finding says how to check new wording" "$FT_ERR" 'lint-prose.sh "<the new title>"'
lint_blocked edit 7 --body-file "$LB"
ft_has "a body finding names the body" "$FT_ERR" "In the body:"
ft_has "a body finding names the file to edit" "$FT_ERR" "Edit $LB, then check it alone:"
ft_has "a body finding says to apply the fixes" "$FT_ERR" "Apply the fixes above"
lint_blocked comment 7 --body-file "$LB"
ft_has "a comment finding names the comment" "$FT_ERR" "In the comment:"
unset STUB_LINT

# An AI-attribution line stops every text-sending verb, with a clean prose lint. The hook cannot
# read a body that the same command writes, so the script is the last guard.
AB="$FT_WORK/attrbody.txt"
for footer in '🤖 Generated with [Claude Code](https://claude.com/claude-code)' \
              'Co-Authored-By: Claude <noreply@anthropic.com>'; do
  printf 'Original text.\n\n%s\n' "$footer" >"$AB"
  : >"$FT_WORK/linted.log"
  lint_blocked create "T" --body-file "$AB" --head h
  lint_blocked edit 7 --body-file "$AB"
  lint_blocked comment 7 --body-file "$AB"
  ft_has "an attribution refusal names the body" "$FT_ERR" "AI-attribution"
  ft_has "an attribution refusal says what to delete" "$FT_ERR" "Delete that line from"
  ft_eq "the prose linter never ran for: $footer" "$(wc -c <"$FT_WORK/linted.log" | tr -d ' ')" 0
done
lint_blocked edit 7 --title "Add x 🤖"
ft_has "an attribution refusal names the title" "$FT_ERR" "the title carries an AI-attribution line"

# A leading draft marker is not linted (issue 406). The same letters in the middle of a title are.
: >"$FT_WORK/linted.log"
FORGEJO_TOOL=tea ft_run "lint: leading marker is dropped" "$S" create "WIP: Add the hook" --body-file "$LB" --head h --base main
ft_eq "exit" "$FT_RC" 0
ft_eq "linter read the title without the marker" "$(grep -c 'WIP' "$FT_WORK/linted.log" || true)" 0
ft_has "linter read the rest of the title" "$(cat "$FT_WORK/linted.log")" "Add the hook"
: >"$FT_WORK/linted.log"
ft_run "lint: bracket marker is dropped" "$S" edit 7 --title "[WIP] Add the hook"
ft_eq "linter read the title without the bracket marker" "$(grep -c 'WIP' "$FT_WORK/linted.log" || true)" 0
: >"$FT_WORK/linted.log"
ft_run "lint: a marker in the middle stays" "$S" edit 7 --title "Add the WIP hook"
ft_has "linter read the middle marker" "$(cat "$FT_WORK/linted.log")" "Add the WIP hook"

# A linter that can't run stops the write too. This is the fail-closed rule.
lint_unavailable() {
  ft_run "lint unavailable: $*" "$S" "$@"
  ft_eq "exit 69 for: $*" "$FT_RC" 69
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
export STUB_LINT=broken
lint_unavailable comment 7 --body-file "$LB"
lint_unavailable create "T" --body-file "$LB" --head h
ft_has "a broken linter says to install its tools" "$FT_ERR" "mise install"
unset STUB_LINT
ft_linter missing
lint_unavailable comment 7 --body-file "$LB"
ft_has "a missing linter says how to restore it" "$FT_ERR" "git submodule update --init .claude/agent-standards"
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

# No variable that the script reads turns the lint off.
for kv in FORGEJO_LINT=off FORGEJO_NO_LINT=1 FORGEJO_SKIP_LINT=1 SKIP_LINT=1 NO_LINT=1 FORGEJO_LINTER=/bin/true LINTER=/bin/true FORGEJO_TEST=1 CI=1; do
  export "${kv%%=*}=${kv#*=}"
  STUB_LINT=finding ft_run "no off switch: $kv" "$S" comment 7 --body-file "$LB"
  ft_eq "still blocked with $kv" "$FT_RC" 65
  ft_eq "nothing sent with $kv" "$(reqs REQ)" 0
  unset "${kv%%=*}"
done

ft_summary
