#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-pr-bind.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-pr-bind.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools fj tea curl
export FORGEJO_RETRY_SLEEP=0

# A stub stands in for the vcs binary. It answers `pr status` and `ci failed` from files.
cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "pr status") cat "$FT_WORK/stub-status"; exit "$(cat "$FT_WORK/stub-status-rc")" ;;
  "ci failed") cat "$FT_WORK/stub-reds"; exit 0 ;;
esac
echo "vcs: no verb"
exit 64
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub"
set_stub() { # set_stub <status-ci> <reds>
  printf 'open\tfalse\ttrue\t\t%s\t%s\thttps://git.grey.ooo/o/r/pulls/7\n' "$1" "$SHA" >"$FT_WORK/stub-status"
  printf '%s' "$2" >"$FT_WORK/stub-reds"
  echo 0 >"$FT_WORK/stub-status-rc"
}

S=forgejo-pr-bind.sh
SHA=0123456789abcdef0123456789abcdef01234567
KL1='repos_o_r_pulls_state_open_limit_50_page_1'
KL2='repos_o_r_pulls_state_open_limit_50_page_2'
KP='repos_o_r_pulls_7'
KS1="repos_o_r_commits_${SHA}_statuses_limit_50_page_1"
KS2="repos_o_r_commits_${SHA}_statuses_limit_50_page_2"
KR="repos_o_r_actions_runs_page_1_limit_50_head_sha_${SHA}"

pr() { # pr <number> <head-ref>
  jq -nc --arg sha "$SHA" --argjson n "$1" --arg ref "$2" \
    '{number:$n, state:"open", draft:false, mergeable:true, merged:false, conflicted_files:null,
      html_url:("https://git.grey.ooo/o/r/pulls/" + ($n | tostring)), head:{sha:$sha, ref:$ref}}'
}

setup_red() {
  set_stub failure $'900\t1001\tUnit\tunit test failed\n'
  ft_fixture "$KL1" "$(jq -sc '.' <(pr 7 feat/x) <(pr 5 other))"
  ft_fixture "$KL2" '[]'
  ft_fixture "$KP" "$(pr 7 feat/x)"
  ft_fixture "$KS1" "$(jq -nc '[{id:2,context:"CI / Lint (pull_request)",status:"success",target_url:"/o/r/actions/runs/50/jobs/0"},
    {id:1,context:"CI / Unit (pull_request)",status:"failure",target_url:"/o/r/actions/runs/50/jobs/1"}]')"
  ft_fixture "$KS2" '[]'
  ft_fixture "$KR" "$(jq -nc --arg s "$SHA" '{workflow_runs:[{id:900,index_in_repo:50,commit_sha:$s,status:"failure"}]}')"
  ft_fixture 'repos_o_r_actions_runs_900_jobs' \
    "$(jq -nc '[{id:1000,attempt:1,name:"Lint"},{id:1001,attempt:1,name:"Unit"}]')"
  ft_fixture 'repos_o_r_actions_jobs_1001_logs' $'2026-10-04T13:04:22.0000000Z ::error::unit test failed\n'
}

# --- a branch with a red job ----------------------------------------------------------------------------------
setup_red
ft_run "by branch" "$S" --branch feat/x
ft_eq "exit" "$FT_RC" 0
ft_eq "two rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 2
ft_eq "the pr row" "$(sed -n 1p <<<"$FT_OUT")" \
  "$(printf 'pr\t7\topen\tfalse\ttrue\t\tfailure\t%s\thttps://git.grey.ooo/o/r/pulls/7' "$SHA")"
ft_eq "the red row" "$(sed -n 2p <<<"$FT_OUT")" "$(printf 'red\t900\t1001\tUnit\tunit test failed')"
ft_has "says how to wait" "$FT_ERR" "watch-pr.sh 7"
ft_has "names the short sha" "$FT_ERR" "0123456"
ft_clean_output "rows"

# --- the search -----------------------------------------------------------------------------------------------
ft_fixture 'repos_o_r_pulls_5' "$(pr 5 other)"
ft_run "other branch" "$S" --branch other
ft_eq "exit" "$FT_RC" 0
ft_has "takes the pull request of that head" "$FT_OUT" "$(printf 'pr\t5\t')"
ft_run "no pull request for the branch" "$S" --branch nope
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_has "says why" "$FT_ERR" "no open pull request has the head branch nope"
ft_fixture "$KL1" "$(jq -sc '.' <(pr 5 feat/x) <(pr 7 feat/x))"
ft_run "two pull requests, one head" "$S" --branch feat/x
ft_eq "exit" "$FT_RC" 0
ft_has "takes the newest" "$FT_OUT" "$(printf 'pr\t7\t')"
ft_has "says so" "$FT_ERR" "more than one open pull request"

# --- the current branch ---------------------------------------------------------------------------------------
setup_red
git -C "$FT_WORK/repo" switch -q -c feat/x 2>/dev/null || git -C "$FT_WORK/repo" checkout -q -b feat/x
ft_run "current branch" "$S"
ft_eq "exit" "$FT_RC" 0
ft_has "finds pull request 7" "$FT_OUT" "$(printf 'pr\t7\t')"

# --- an index -------------------------------------------------------------------------------------------------
setup_red
ft_run "an index" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_lacks "no search" "$(cat "$FT_WORK/calls.log")" "state=open"
ft_run "an index and --repo" "$S" 7 --repo o/r
ft_eq "exit" "$FT_RC" 0

# --- green ----------------------------------------------------------------------------------------------------
set_stub success ''
ft_run "green" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_has "success" "$FT_OUT" "$(printf '\tsuccess\t')"

# --- a failed call --------------------------------------------------------------------------------------------
echo 1 >"$FT_WORK/stub-status-rc"
: >"$FT_WORK/stub-status"
ft_run "the pull request is missing" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""

# --- usage ----------------------------------------------------------------------------------------------------
for args in "abc" "7 8" "7 --branch x" "--nope" "--branch" "7 --repo" "1234567"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
