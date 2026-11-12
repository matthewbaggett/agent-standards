#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-lib.sh: forgejo_clean, forgejo_resolve_repo,
# forgejo_pick, and forgejo_tool_line. Each script has its own test for the rest.
#
# Usage: tools/forgejo/forgejo-lib.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$FT_HERE/forgejo-lib.sh"

# --- forgejo_clean -----------------------------------------------------------------
FT_CASE="forgejo_clean"
got="$(printf '\033[1;31mred\033[0m \xe2\x81\xa8bidi\xe2\x81\xa9 STYLE()plain\n' | forgejo_clean)"
ft_eq "strips colour, bidi, and STYLE()" "$got" "red bidi plain"

# --- forgejo_field -----------------------------------------------------------------
FT_CASE="forgejo_field"
got="$(printf 'a\tb\nc\rd' | forgejo_field)"
ft_eq "tab, newline, and CR become spaces" "$got" "a b c d"

# --- forgejo_resolve_repo -------------------------------------------------------------
# Run in a subshell, because the function exits on an error.
resolve() {
  (
    cd "$FT_WORK/repo"
    git remote set-url origin "$1"
    FORGEJO_HOST=""
    forgejo_resolve_repo "${2:-}"
    printf '%s %s' "$FORGEJO_HOST" "$FORGEJO_REPO"
  )
}
FT_CASE="forgejo_resolve_repo"
ft_eq "https remote" "$(resolve 'https://git.grey.ooo/Grey.ooo/agent-standards.git')" "git.grey.ooo Grey.ooo/agent-standards"
ft_eq "https remote with a user" "$(resolve 'https://me@git.grey.ooo/o/r')" "git.grey.ooo o/r"
ft_eq "scp-style remote" "$(resolve 'git@git.grey.ooo:o/r.git')" "git.grey.ooo o/r"
ft_eq "ssh remote with a port" "$(resolve 'ssh://git@git.grey.ooo:2222/o/r.git')" "git.grey.ooo o/r"
ft_eq "--repo overrides the repo, not the host" "$(resolve 'https://git.grey.ooo/o/r.git' 'x/y')" "git.grey.ooo x/y"
rc=0
resolve 'https://git.grey.ooo/o/r.git' 'not-a-repo' >/dev/null 2>&1 || rc=$?
ft_eq "bad --repo exits 64" "$rc" 64
# A broken .git names the cause. It does not blame the remote.
mkdir -p "$FT_WORK/broken/.git/objects" "$FT_WORK/broken/.git/refs"
rc=0
got="$(cd "$FT_WORK/broken" && FORGEJO_HOST="" forgejo_resolve_repo 2>&1)" || rc=$?
ft_eq "a broken .git exits 1" "$rc" 1
case "$got" in *"isn't a git repository"*) rc=0 ;; *) rc=1 ;; esac
ft_eq "a broken .git says it is not a git repository" "$rc" 0
case "$got" in *"no origin remote"*) rc=1 ;; *) rc=0 ;; esac
ft_eq "a broken .git does not say no origin remote" "$rc" 0
got="$(cd "$FT_WORK/repo" && git remote remove origin && FORGEJO_HOST="" forgejo_resolve_repo 2>&1)" || true
case "$got" in *"no origin remote"*) rc=0 ;; *) rc=1 ;; esac
ft_eq "a working repo with no origin still says no origin remote" "$rc" 0
(cd "$FT_WORK/repo" && git remote add origin 'https://git.grey.ooo/o/r.git')
# A folder whose origin is not the project repo gets a warning on stderr (lexi issue 3).
warn_case() {  # $1 = project repo or empty, $2 = project dir or empty, $3 = --repo value
  (
    cd "$FT_WORK/repo"
    git remote set-url origin 'https://git.grey.ooo/o/r.git'
    export FORGEJO_PROJECT_REPO="$1" CLAUDE_PROJECT_DIR="$2"
    FORGEJO_HOST=""
    # shellcheck disable=SC2069  # keep stderr, drop stdout
    forgejo_resolve_repo "${3:-}" 2>&1 >/dev/null
  )
}
FT_CASE="forgejo_warn_wrong_folder"
ft_has "a project repo that differs warns" "$(warn_case 'x/proj' '')" "WARNING: origin of"
ft_has "the warning names the project repo" "$(warn_case 'x/proj' '')" "project repo is x/proj"
ft_eq "a matching project repo is silent" "$(warn_case 'O/R' '')" ""
ft_eq "an unknown project is silent" "$(warn_case '' '')" ""
ft_eq "--repo is silent" "$(warn_case 'x/proj' '' 'x/proj')" ""
mkdir -p "$FT_WORK/proj"
git init -q -b main "$FT_WORK/proj"
git -C "$FT_WORK/proj" remote add origin 'git@git.grey.ooo:x/proj.git'
ft_has "CLAUDE_PROJECT_DIR gives the project repo" "$(warn_case '' "$FT_WORK/proj")" "project repo is x/proj"
# A second argument names another remote. The default stays origin.
resolve_remote() {
  (
    cd "$FT_WORK/repo"
    git remote set-url origin 'https://git.grey.ooo/o/r.git'
    git remote remove up 2>/dev/null || true
    git remote add up 'git@other.example:x/y.git'
    FORGEJO_HOST=""
    forgejo_resolve_repo "${1:-}" "${2:-}"
    printf '%s %s' "$FORGEJO_HOST" "$FORGEJO_REPO"
  )
}
ft_eq "a named remote gives its host and repo" "$(resolve_remote '' up)" "other.example x/y"
ft_eq "an empty remote name means origin" "$(resolve_remote '' '')" "git.grey.ooo o/r"
ft_eq "--repo overrides the repo of a named remote" "$(resolve_remote 'a/b' up)" "other.example a/b"
rc=0
resolve_remote '' nosuch >/dev/null 2>&1 || rc=$?
ft_eq "a missing remote with no --repo exits 1" "$rc" 1
ft_has "the message names the remote" "$(resolve_remote '' nosuch 2>&1 || true)" "no nosuch remote"

# --- forgejo_pick ----------------------------------------------------------------------
pick() {
  (
    cd "$FT_WORK/repo"
    PATH="$FT_WORK/bin"
    FORGEJO_HOST="$FT_HOST"
    forgejo_pick "$@"
    printf '%s' "$FORGEJO_PICKED"
  )
}
FT_CASE="forgejo_pick"
ft_tools fj tea curl
ft_eq "first covered tool wins" "$(pick fj tea curl)" "fj"
ft_eq "skips a tool the task doesn't cover" "$(pick tea curl)" "tea"
ft_eq "FORGEJO_TOOL forces a covered tool" "$(FORGEJO_TOOL=curl pick fj tea curl)" "curl"
rc=0
FORGEJO_TOOL=fj pick tea curl >/dev/null 2>&1 || rc=$?
ft_eq "a forced tool the task doesn't cover exits 69" "$rc" 69
ft_tools tea curl
ft_eq "skips a tool that isn't installed" "$(pick fj tea curl)" "tea"
ft_tools fj tea curl
ft_eq "skips a tool with no login" "$(STUB_FJ_LOGIN=none pick fj tea curl)" "tea"
ft_tools
rc=0
pick fj tea curl >/dev/null 2>&1 || rc=$?
ft_eq "no tool exits 69" "$rc" 69

# --- forgejo_is_claim_line -----------------------------------------------------------
FT_CASE="forgejo_is_claim_line"
is_claim() { printf "%s" "$1" >"$FT_WORK/c.txt"; forgejo_is_claim_line "$FT_WORK/c.txt" && echo yes || echo no; }
ft_eq "an exact claim line" "$(is_claim "$FT_CLAIM_LINE")" yes
ft_eq "with one trailing newline" "$(is_claim "$FT_CLAIM_LINE"$'\n')" yes
ft_eq "with two trailing newlines" "$(is_claim "$FT_CLAIM_LINE"$'\n\n')" no
ft_eq "with a second line" "$(is_claim "$FT_CLAIM_LINE"$'\nmore')" no
ft_eq "an empty file" "$(is_claim "")" no
ft_eq "a missing file" "$(forgejo_is_claim_line "$FT_WORK/none.txt" && echo yes || echo no)" no

# --- forgejo_is_error_body -----------------------------------------------------------------
FT_CASE="forgejo_is_error_body"
is_err() { forgejo_is_error_body "$1" && echo yes || echo no; }
ft_eq "the full error object" "$(is_err '{"message":"m","url":"u","errors":[]}')" yes
ft_eq "an error object with no errors key" "$(is_err '{"message":"m","url":"u"}')" yes
ft_eq "an object with another key is data" "$(is_err '{"message":"m","url":"u","id":3}')" no
ft_eq "an object with no url is data" "$(is_err '{"message":"m"}')" no
ft_eq "a list is data" "$(is_err '[{"message":"m","url":"u"}]')" no
ft_eq "an empty body is not an error" "$(is_err '')" no
ft_eq "a blank body is not an error" "$(is_err $'  \n')" no
ft_eq "log text is not an error" "$(is_err '2026-10-04T13:04:21Z started')" no
# A page of 50 CI runs is 750 KB. The check must stay fast on a body that size.
big="$(jq -nc '{workflow_runs: [range(0;50) | {id:., pad:("x" * 15000)}]}')"
start=$SECONDS
ft_eq "a large body is data" "$(is_err "$big")" no
ft_eq "a large body takes under 5 seconds" "$(( SECONDS - start < 5 ))" 1

# --- forgejo_api_call: a plain-text 404 --------------------------------------------------------
FT_CASE="forgejo_api_call"
ft_tools tea curl
# stubbed <command>...: run a lib function in a subshell where PATH holds only the stubs.
stubbed() (
  cd "$FT_WORK/repo"
  PATH="$FT_WORK/bin"
  FORGEJO_HOST="$FT_HOST"
  FORGEJO_REPO=o/r
  "$@"
)
ft_fixture 'repos_o_r_x' '{"ok":1}'
ft_eq "a good body passes" "$(stubbed forgejo_api_call tea repos/o/r/x)" '{"ok":1}'
rc=0
STUB_TEA_404=text stubbed forgejo_api_call tea repos/o/r/x >/dev/null 2>&1 || rc=$?
ft_eq "tea's plain-text 404 is a failure" "$rc" 1
rc=0
STUB_TEA_404=short stubbed forgejo_api_call tea repos/o/r/x >/dev/null 2>&1 || rc=$?
ft_eq "tea's short error object is a failure" "$rc" 1

# --- FORGEJO_ERR_FILE and forgejo_check_denied -------------------------------------------------
FT_CASE="forgejo_check_denied"
errf="$FT_WORK/err.txt"
: >"$errf"
rc=0
FORGEJO_ERR_FILE="$errf" stubbed forgejo_check_denied repos/o/r/x || rc=$?
ft_eq "an empty file is no denial" "$rc" 0
rc=0
STUB_TEA_403=1 FORGEJO_ERR_FILE="$errf" stubbed forgejo_api_call tea 'repos/o/r/x' >/dev/null 2>&1 || rc=$?
ft_eq "a refused call fails" "$rc" 1
ft_has "the call kept the body" "$(cat "$errf")" "required scope"
rc=0
FORGEJO_ERR_FILE="$errf" stubbed forgejo_check_denied 'admin/x?limit=50&page=1' >/dev/null 2>"$FT_WORK/denied.txt" || rc=$?
ft_eq "a denial exits 77" "$rc" 77
ft_eq "one line" "$(wc -l <"$FT_WORK/denied.txt" | tr -d ' ')" 1
ft_lacks "the query is not in the line" "$(cat "$FT_WORK/denied.txt")" "limit=50"
: >"$errf"
STUB_TEA_403=other FORGEJO_ERR_FILE="$errf" stubbed forgejo_api_call tea 'repos/o/r/x' >/dev/null 2>&1 || true
rc=0
FORGEJO_ERR_FILE="$errf" stubbed forgejo_check_denied repos/o/r/x || rc=$?
ft_eq "another error is no denial" "$rc" 0
rc=0
STUB_TEA_403=1 stubbed forgejo_api_call tea 'repos/o/r/x' >/dev/null 2>&1 || rc=$?
ft_eq "with no file the call still fails" "$rc" 1
: >"$errf"
ft_tools curl
STUB_CURL_HTTP=401 FORGEJO_ERR_FILE="$errf" stubbed forgejo_api_call curl 'repos/o/r/x' >/dev/null 2>&1 || true
ft_has "curl asked for the body" "$(cat "$FT_WORK/calls.log")" "--fail-with-body"
ft_has "curl kept the body" "$(cat "$errf")" "token is required"
: >"$FT_WORK/calls.log"
ft_fixture 'repos_o_r_x' '{"ok":1}'
stubbed forgejo_api_call curl 'repos/o/r/x' >/dev/null
ft_lacks "no file, no new flag" "$(cat "$FT_WORK/calls.log")" "--fail-with-body"
ft_tools tea curl

# --- forgejo_ci_summary -------------------------------------------------------------------------
FT_CASE="forgejo_ci_summary"
ci_word() { forgejo_ci_summary abc && printf '%s' "$FORGEJO_CI"; }
ft_fixture 'repos_o_r_commits_abc_statuses_limit_50_page_1' '[{"id":3,"context":"a","status":"success"},{"id":2,"context":"b","status":"pending"},{"id":1,"context":"b","status":"failure"}]'
ft_fixture 'repos_o_r_commits_abc_statuses_limit_50_page_2' '[]'
ft_eq "the newest row of each context, worst wins" "$(stubbed ci_word)" pending

# --- forgejo_status_rows ------------------------------------------------------------------------
FT_CASE="forgejo_status_rows"
ft_fixture 'repos_o_r_commits_abc_statuses_limit_50_page_1' '[{"id":3,"context":"a","status":"success","target_url":"/r/3","description":"x"},{"id":2,"context":"b","status":"pending","target_url":null},{"id":1,"context":"b","status":"failure","target_url":"/r/1"}]'
rows() { forgejo_status_rows abc && printf '%s' "$FORGEJO_BODY"; }
ft_eq "one row of each context, newest first, three keys" "$(stubbed rows)" \
  '[{"context":"a","status":"success","target_url":"/r/3"},{"context":"b","status":"pending","target_url":null}]'
ft_fixture 'repos_o_r_commits_abc_statuses_limit_50_page_1' '[]'
ft_eq "no statuses give an empty list" "$(stubbed rows)" '[]'

# --- forgejo_tool_line ------------------------------------------------------------------
FT_CASE="forgejo_tool_line"
ft_eq "names the tool on stderr" "$(forgejo_tool_line tea 2>&1 >/dev/null)" "forgejo: tool=tea"

# --- forgejo_trace_stamp ----------------------------------------------------------------------
FT_CASE="forgejo_trace_stamp"
stamp() { # stamp <trace> <text>: the stamped file, as the tracker would receive it
  local f="$FT_WORK/stamp.txt"
  printf '%s' "$2" >"$f"
  CLAUDE_CODE_SESSION_ID="${SID-sess-1}" forgejo_trace_stamp "$f" "$1"
  cat -- "$f"
}
host="$(hostname -s)"
out="$(stamp 'failure-triage:step-2' $'Body one.\nBody two.\n')"
last() { printf '%s\n' "$1" | tail -n 1; }
ft_eq "the last line is the hidden marker" "$(last "$out" | sed 's/ at=[^ ]* -->$/ at=T -->/')" \
  "<!-- trace skill=failure-triage step=step-2 session=sess-1 host=$host at=T -->"
ft_match "the time is UTC and ISO 8601" "$(last "$out")" ' at=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z -->$'
ft_eq "the text comes first, unchanged" "$(printf '%s\n' "$out" | head -n 2)" $'Body one.\nBody two.'
ft_eq "one blank line sits before the marker" "$(printf '%s\n' "$out" | sed -n 3p)" ""
ft_eq "the body has four lines in all" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 4
ft_lacks "the first line is not the marker" "$(printf '%s\n' "$out" | sed -n 1p)" "<!-- trace"
out="$(stamp 'weekly' 'Text')"
ft_has "no step gives ?" "$(last "$out")" "skill=weekly step=? "
out="$(SID='' stamp '' 'Text')"
ft_has "no trace and no session give ?" "$(last "$out")" "skill=? step=? session=? "
out="$(stamp 'a b>c--d:e -->f' 'Text')"
ft_lacks "a hostile value cannot end the comment early" "$(last "$out" | sed 's/ -->$//')" "-->"
ft_has "a hostile value is made safe" "$(last "$out")" "skill=a_b_c-d step=e_-_f "
out="$(stamp 'old:1' $'Kept text.\n\n<!-- trace skill=x step=y session=z host=h at=t -->\n')"
ft_eq "an old last-line trace is replaced, never doubled" "$(printf '%s\n' "$out" | grep -c '^<!-- trace ')" 1
ft_eq "the text before the old last-line trace stays" "$(printf '%s\n' "$out" | head -n 1)" "Kept text."
ft_has "the replaced marker is still last" "$(last "$out")" "<!-- trace skill=old step=1 "
out="$(stamp 'old:1' $'<!-- trace skill=x step=y session=z host=h at=t -->\nKept text.\n')"
ft_eq "an old first-line trace moves to the end, never doubled" "$(printf '%s\n' "$out" | grep -c '^<!-- trace ')" 1
ft_eq "the text of an old first-line trace stays first" "$(printf '%s\n' "$out" | head -n 1)" "Kept text."
claim='⏳ claim host=h session=s pid=1 since=2026-10-24T20:00Z'
out="$(stamp 'weekly:1' "$claim")"
ft_eq "an exact claim line is not stamped" "$out" "$claim"

# --- forgejo_tea_login ------------------------------------------------------------------
FT_CASE="forgejo_tea_login"
FORGEJO_HOST=git.grey.ooo
ft_eq "no robot login: nothing" "$(stubbed forgejo_tea_login)" ""
ft_eq "a login named forgejo-mcp wins" "$(STUB_TEA_ROBOT=1 stubbed forgejo_tea_login)" "forgejo-mcp"
ft_eq "a login whose user is robot is next" "$(STUB_TEA_ROBOT=user stubbed forgejo_tea_login)" "bot"
ft_eq "FORGEJO_TEA_LOGIN overrides" "$(FORGEJO_TEA_LOGIN=other STUB_TEA_ROBOT=1 stubbed forgejo_tea_login)" "other"
ft_eq "FORGEJO_TEA_LOGIN=default turns it off" "$(FORGEJO_TEA_LOGIN=default STUB_TEA_ROBOT=1 stubbed forgejo_tea_login)" ""

ft_summary
