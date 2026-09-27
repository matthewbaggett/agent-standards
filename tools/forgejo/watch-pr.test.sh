#!/usr/bin/env bash
# Test table for tools/forgejo/watch-pr.sh.
#
# Each case runs the watcher in a new, temporary git clone. A stub `tea` answers the API calls
# from JSON fixtures. The clone's remote carries `refs/pull/7/head`, the same as Forgejo.
#
# Usage: tools/forgejo/watch-pr.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# A git hook or a worktree session can set these. They would point each temporary repo at the
# wrong place.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

watch="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/watch-pr.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

# The stub answers `tea api repos/o/r/<path>` from the files in $FIXTURES.
mkdir -p "$work/bin"
cat > "$work/bin/tea" <<'STUB'
#!/usr/bin/env bash
path="${2#repos/o/r/}"
case "$path" in
  pulls/*) cat "$FIXTURES/pr.json" ;;
  commits/*/status*) cat "$FIXTURES/status.json" ;;
  branch_protections/*)
    if [ -f "$FIXTURES/protection.json" ]; then cat "$FIXTURES/protection.json"; else exit 1; fi ;;
  *) echo "stub tea: no fixture for $path" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/tea"
export TEA="$work/bin/tea"

# Builds a remote with main and a pull request head. With "conflict", both sides edit one line.
make_repo() {
  local dir="$1" kind="$2"
  git init -q -b main "$dir/origin"
  (
    cd "$dir/origin"
    echo base > file.txt
    git add file.txt && git commit -qm base
    git switch -qc topic
    echo topic > "$([ "$kind" = conflict ] && echo file.txt || echo other.txt)"
    git add -A && git commit -qm topic
    git update-ref refs/pull/7/head topic
    git switch -q main
    if [ "$kind" = conflict ]; then echo main > file.txt && git commit -qam main; fi
  )
  git clone -q "$dir/origin" "$dir/clone"
}

pr_json() {
  printf '{"state":"%s","merged":%s,"head":{"sha":"abc1234def"},"base":{"ref":"main"}}' "$1" "$2"
}

# status_json <context>=<status> ...
status_json() {
  local items="" pair
  for pair in "$@"; do
    items+="${items:+,}{\"context\":\"${pair%%=*}\",\"status\":\"${pair#*=}\",\"target_url\":\"/run/1\"}"
  done
  printf '{"statuses":[%s]}' "$items"
}

# run_case <name> <expected exit> <expected text> <repo kind> <pr json> <status json> [protection json]
run_case() {
  local name="$1" want="$2" text="$3" kind="$4" dir
  dir="$work/$name"
  mkdir -p "$dir/fixtures"
  make_repo "$dir" "$kind"
  echo "$5" > "$dir/fixtures/pr.json"
  echo "$6" > "$dir/fixtures/status.json"
  [ -z "${7:-}" ] || echo "$7" > "$dir/fixtures/protection.json"

  local out status
  set +e
  out="$(cd "$dir/clone" && FIXTURES="$dir/fixtures" "$watch" 7 --repo o/r --interval 0 --timeout 0 2>&1)"
  status=$?
  set -e
  if [ "$status" = "$want" ] && grep -qF -- "$text" <<<"$out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: $name (want exit $want and '$text', got exit $status)"
    echo "  | ${out//$'\n'/$'\n'  | }"
  fi
}

open="$(pr_json open false)"
protection='{"status_check_contexts":["CI / * (pull_request)","Lint / * (pull_request_target)"]}'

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

set +e
"$watch" 2>/dev/null; usage_status=$?
"$watch" 7 --bogus 2>/dev/null; bogus_status=$?
set -e
if [ "$usage_status" = 64 ] && [ "$bogus_status" = 64 ]; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  echo "FAIL: usage (want exit 64 twice, got $usage_status and $bogus_status)"
fi

echo "watch-pr.test: $pass passed, $fail failed."
[ "$fail" -eq 0 ]
