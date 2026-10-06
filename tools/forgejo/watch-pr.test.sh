#!/usr/bin/env bash
# Test table for tools/forgejo/watch-pr.sh.
#
# Each case runs the watcher in a new, temporary git clone. The clone's remote carries
# `refs/pull/7/head`, the same as Forgejo. The stubs of forgejo-test-lib.sh answer the API calls
# from JSON fixtures, so the cases cover the lib path: the tool order, the forced tool, the
# `forgejo: tool=<x>` line, and a failed read. The first block of cases are the rows of the
# script from before it moved onto the lib. Their names, exit codes, and texts are unchanged.
#
# Usage: tools/forgejo/watch-pr.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
# The clone's remote is a folder, so the host can't come from it. It comes from here.
export FORGEJO_HOST="$FT_HOST"

# Builds a remote with main and a pull request head, then clones it to $FT_WORK/repo, where
# ft_run runs the script. With "conflict", both sides edit one line.
make_repo() {
  local kind="$1" origin="$FT_WORK/origin"
  rm -rf "$origin" "$FT_WORK/repo"
  git init -q -b main "$origin"
  (
    cd "$origin"
    echo base >file.txt
    git add file.txt && git commit -qm base
    git switch -qc topic
    echo topic >"$([ "$kind" = conflict ] && echo file.txt || echo other.txt)"
    git add -A && git commit -qm topic
    git update-ref refs/pull/7/head topic
    git switch -q main
    if [ "$kind" = conflict ]; then echo main >file.txt && git commit -qam main; fi
  )
  git clone -q "$origin" "$FT_WORK/repo"
}

pr_json() {
  printf '{"state":"%s","merged":%s,"head":{"sha":"abc1234def"},"base":{"ref":"main"}}' "$1" "$2"
}

# status_json <context>=<status> ...: a list of rows, oldest first. Each gets the next id.
status_json() {
  local items="" pair id=0
  for pair in "$@"; do
    id=$((id + 1))
    items+="${items:+,}{\"id\":$id,\"context\":\"${pair%%=*}\",\"status\":\"${pair#*=}\",\"target_url\":\"/run/1\"}"
  done
  printf '[%s]' "$items"
}

# set_fixtures <pr json> <status json> [protection json]: the answers of the stubs. The statuses
# are page 1. Page 2 is empty, so the lib stops there.
set_fixtures() {
  rm -f "$FT_WORK"/fix/*.json
  ft_fixture 'repos_o_r_pulls_7' "$1"
  ft_fixture 'repos_o_r_commits_abc1234def_statuses_limit_50_page_1' "$2"
  ft_fixture 'repos_o_r_commits_abc1234def_statuses_limit_50_page_2' '[]'
  [ -z "${3:-}" ] || ft_fixture 'repos_o_r_branch_protections_main' "$3"
  return 0
}

# run_case <name> <expected exit> <expected text> <repo kind> <pr json> <status json> [protection json]
# The text may sit on stdout or stderr. The tool line, and no other, sits on stderr. No case
# calls `fj`, which has no raw API.
run_case() {
  local name="$1" want="$2" text="$3" kind="$4"
  ft_tools fj tea curl
  make_repo "$kind"
  set_fixtures "$5" "$6" "${7:-}"
  ft_run "$name" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
  ft_eq "exit" "$FT_RC" "$want"
  ft_has "text" "$FT_OUT"$'\n'"$FT_ERR" "$text"
  ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
  ft_eq "one tool line" "$(grep -c '^forgejo: tool=' <<<"$FT_ERR")" 1
  ft_has "the RESULT line is on stdout" "$FT_OUT" "RESULT: "
  ft_lacks "no tool line on stdout" "$FT_OUT" "forgejo:"
  ft_eq "fj not called" "$(ft_calls fj)" 0
}

open="$(pr_json open false)"
protection='{"status_check_contexts":["CI / * (pull_request)","Lint / * (pull_request_target)"]}'

# --- the rows from before the move onto the lib -----------------------------------------------
run_case green 0 "merges cleanly" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "CI / b (pull_request)=success")"
run_case failed-check 1 "CI / b (pull_request)  /run/1" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "CI / b (pull_request)=failure")"
run_case error-check 1 "a check failed" clean "$open" \
  "$(status_json "CI / a (pull_request)=error")"
run_case conflict 2 "  file.txt" conflict "$open" \
  "$(status_json "CI / a (pull_request)=success")"
run_case conflict-beats-pending 2 "conflicts with main" conflict "$open" \
  "$(status_json "CI / a (pull_request)=pending")"
run_case merged 3 "the pull request is merged" clean "$(pr_json closed true)" "$(status_json)"
run_case closed 3 "the pull request is closed" clean "$(pr_json closed false)" "$(status_json)"
run_case pending 4 "ci=pending (1/2 done, 0 failed)" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "CI / b (pull_request)=pending")"
run_case no-statuses 4 "ci=pending (0/0 done" clean "$open" "$(status_json)"
run_case required-missing 4 "  Lint / * (pull_request_target)" clean "$open" \
  "$(status_json "CI / a (pull_request)=success")" "$protection"
run_case required-present 0 "merges cleanly" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "Lint / x (pull_request_target)=success")" "$protection"
run_case push-status-not-required 4 "  CI / * (pull_request)" clean "$open" \
  "$(status_json "CI / a (push)=success" "Lint / x (pull_request_target)=success")" "$protection"

# The exact text of the change line and the RESULT line.
run_case green-line 0 "ci=green (2/2 done, 0 failed) merge=clean" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "CI / b (pull_request)=success")"
ft_has "head sha" "$FT_OUT" " #7 head=abc1234 ci=green"
ft_has "RESULT" "$FT_OUT" "RESULT: every check passed and the pull request merges cleanly"
run_case failed-line 1 "Failed checks:" clean "$open" \
  "$(status_json "CI / b (pull_request)=failure")"
ft_has "RESULT" "$FT_OUT" "RESULT: a check failed"
run_case timeout-line 4 "RESULT: timeout after 0s" clean "$open" \
  "$(status_json "CI / a (pull_request)=pending")"
run_case conflict-line 2 "Conflicted files:" conflict "$open" \
  "$(status_json "CI / a (pull_request)=success")"
ft_has "RESULT" "$FT_OUT" "RESULT: the pull request conflicts with main"

# --- the lib path -----------------------------------------------------------------------------
# The newest row of a context wins, as the combined view gave. A fixed check turns green. A newer
# failure turns it red.
run_case newest-row-fixes 0 "ci=green (1/1 done, 0 failed)" clean "$open" \
  "$(status_json "CI / a (pull_request)=failure" "CI / a (pull_request)=success")"
run_case newest-row-breaks 1 "a check failed" clean "$open" \
  "$(status_json "CI / a (pull_request)=success" "CI / a (pull_request)=failure")"
# A status on page 2 counts. The combined view could drop it.
make_repo clean
set_fixtures "$open" "$(status_json "CI / a (pull_request)=success")"
ft_fixture 'repos_o_r_commits_abc1234def_statuses_limit_50_page_2' \
  '[{"id":9,"context":"CI / z (pull_request)","status":"failure","target_url":"/run/9"}]'
ft_fixture 'repos_o_r_commits_abc1234def_statuses_limit_50_page_3' '[]'
ft_tools fj tea curl
ft_run "a failed status on page 2" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 1" "$FT_RC" 1
ft_has "names the check" "$FT_OUT" "CI / z (pull_request)  /run/9"

# A protection rule that can't be read is no rule. The green rows above have no fixture for it.
# A read of the statuses that fails ends the watch with exit 1, not with a RESULT line.
make_repo clean
set_fixtures "$open" "$(status_json "CI / a (pull_request)=success")"
rm -f "$FT_WORK/fix/repos_o_r_commits_abc1234def_statuses_limit_50_page_1.json"
ft_tools fj tea curl
ft_run "the status read fails" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no RESULT line" "$FT_OUT" "RESULT:"
ft_has "says what failed" "$FT_ERR" "forgejo: "

# The host. A remote that is a folder gives none, so the run needs FORGEJO_HOST.
make_repo clean
set_fixtures "$open" "$(status_json "CI / a (pull_request)=success")"
FORGEJO_HOST="" ft_run "no host" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 1" "$FT_RC" 1
ft_has "says why" "$FT_ERR" "cannot read the host"

# The tool cases of every read script: `tea` first, then `curl`, the forced tool, a failed call,
# and no tool. The green case with its rule needs no second tool, so `curl` stays unused while
# `tea` answers.
setup_green() {
  make_repo clean
  set_fixtures "$open" \
    "$(status_json "CI / a (pull_request)=success" "Lint / x (pull_request_target)=success")" "$protection"
}
ft_read_cases setup_green watch-pr.sh 7 --repo o/r --interval 0 --timeout 0

# A forced `curl` keeps to curl for the whole watch, the rule included.
setup_green
ft_tools fj tea curl
FORGEJO_TOOL=curl ft_run "force curl, whole watch" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 0" "$FT_RC" 0
ft_eq "tea made no request" "$(grep -c '^tea api' "$FT_WORK/calls.log" | tr -d ' ' || true)" 0
ft_has "asked for the rule" "$(cat "$FT_WORK/calls.log")" "branch_protections/main"

# --- the pid file -----------------------------------------------------------------------------
pidfile="$FT_WORK/repo/.git/watch-pr-7.pid"
setup_green
ft_tools fj tea curl
ft_run "pid file removed at the end" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no pid file after a finished watch" "$([ -e "$pidfile" ] && echo yes || echo no)" no

# A stale file, left by a killed watcher: --status says none, and a new watch replaces the file.
echo 999999 >"$pidfile"
ft_run "status of a dead pid" watch-pr.sh 7 --status
ft_eq "exit 1" "$FT_RC" 1
ft_has "says not watching" "$FT_OUT" "not watching #7"
ft_run "start over a stale pid" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 0" "$FT_RC" 0
ft_eq "stale file removed" "$([ -e "$pidfile" ] && echo yes || echo no)" no

# A live pid: --status says watching, and a second watcher refuses with exit 5.
sleep 30 &
live=$!
echo "$live" >"$pidfile"
ft_run "status of a live pid" watch-pr.sh 7 --status
ft_eq "exit 0" "$FT_RC" 0
ft_has "names the pid" "$FT_OUT" "watching #7 pid=$live"
ft_run "second watcher refuses" watch-pr.sh 7 --repo o/r --interval 0 --timeout 0
ft_eq "exit 5" "$FT_RC" 5
ft_has "says why" "$FT_ERR" "already has a watcher"
ft_eq "the live pid file stays" "$(cat "$pidfile")" "$live"
kill "$live" 2>/dev/null || true
wait "$live" 2>/dev/null || true
rm -f "$pidfile"

# --- usage ------------------------------------------------------------------------------------
ft_tools fj tea curl
ft_run "usage: no index" watch-pr.sh
ft_eq "exit 64" "$FT_RC" 64
ft_has "usage text" "$FT_ERR" "usage: watch-pr.sh <index>"
ft_run "usage: bogus flag" watch-pr.sh 7 --bogus
ft_eq "exit 64" "$FT_RC" 64
ft_run "usage: index is not a number" watch-pr.sh seven
ft_eq "exit 64" "$FT_RC" 64
ft_run "usage: two indexes" watch-pr.sh 7 8
ft_eq "exit 64" "$FT_RC" 64
ft_eq "no tool ran" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"

ft_summary
