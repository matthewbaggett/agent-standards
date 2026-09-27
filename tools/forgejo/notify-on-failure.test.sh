#!/usr/bin/env bash
# Test table for tools/forgejo/notify-on-failure.sh.
#
# A stub `curl` plays a small Forgejo. It keeps the repo's issues and labels in JSON files, and
# logs each call it gets.
#
# Usage: tools/forgejo/notify-on-failure.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

# shellcheck disable=SC2016 # Each case's check is in single quotes, so it expands in run_case.
set -euo pipefail

notify="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/notify-on-failure.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

mkdir -p "$work/bin"
cat > "$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
method=GET data="" url="" auth=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --data-binary) data="$2"; shift 2 ;;
    --config)
      [ "$2" != - ] || auth="$(sed -n 's/^header = "\(.*\)"$/\1/p')"
      shift 2 ;;
    -H) shift 2 ;;
    -w) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
path="${url#*/api/v1/repos/o/r/}"
printf '%s %s\n' "$method" "${path%%\?*}" >> "$STATE/calls"
printf '%s\n' "$auth" >> "$STATE/auth"
reply() { printf '%s\n%s' "$2" "$1"; exit 0; }
[ ! -f "$STATE/fail" ] || reply 500 '{"message":"boom"}'
case "$method $path" in
  "GET actions/runs/"*) reply 200 '{"html_url":"https://forge.test/o/r/actions/runs/7"}' ;;
  "GET issues?"*)
    reply 200 "$(jq -c '[.[] | select(.state == "open" and (.labels | index("ci-failure")))]' "$STATE/issues.json")" ;;
  "GET labels?"*page=1*) reply 200 "$(cat "$STATE/labels.json")" ;;
  "GET labels?"*) reply 200 '[]' ;;
  "POST labels")
    jq --argjson l "$data" '. + [$l + {id: 9}]' "$STATE/labels.json" > "$STATE/t" && mv "$STATE/t" "$STATE/labels.json"
    reply 201 '{"id":9}' ;;
  "POST issues")
    jq --argjson i "$data" '. + [{number: 42, state: "open", title: $i.title, body: $i.body, labels: ["ci-failure"]}]' \
      "$STATE/issues.json" > "$STATE/t" && mv "$STATE/t" "$STATE/issues.json"
    reply 201 '{"number":42}' ;;
  "POST issues/"*/comments)
    printf '%s\n' "$data" >> "$STATE/comments"
    reply 201 '{}' ;;
  "PATCH issues/"*)
    n="${path#issues/}"
    jq --argjson n "$n" 'map(if .number == $n then .state = "closed" else . end)' "$STATE/issues.json" > "$STATE/t" \
      && mv "$STATE/t" "$STATE/issues.json"
    reply 201 '{}' ;;
esac
reply 404 '{"message":"stub: no route"}'
STUB
chmod +x "$work/bin/curl"
export CURL="$work/bin/curl"

export GITHUB_SERVER_URL=https://forge.test GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=1234 GITHUB_RUN_NUMBER=7
export GITHUB_SHA=0123456789abcdef GITHUB_WORKFLOW="Security sweep" NOTIFY_TOKEN=s3cret-token

open_issue='[{"number":5,"state":"open","title":"Workflow failing: Security sweep","body":"","labels":["ci-failure"]}]'
other_issue='[{"number":6,"state":"open","title":"Workflow failing: Other","body":"","labels":["ci-failure"]}]'

# run_case <name> <expected exit> <issues json> <labels json> <check> -- <args...>
# <check> is a shell test that runs in the state directory after the script. Each check is in
# single quotes on purpose, so it expands there and not here (see the SC2016 note at the top).
run_case() {
  local name="$1" want="$2" issues="$3" labels="$4" check="$5" got=0
  shift 6
  export STATE="$work/$name"
  mkdir -p "$STATE"
  echo "$issues" > "$STATE/issues.json"
  echo "$labels" > "$STATE/labels.json"
  touch "$STATE/calls" "$STATE/auth" "$STATE/comments"
  [ "$name" != api-error ] || touch "$STATE/fail"
  "$notify" "$@" > "$STATE/out" 2>&1 || got=$?
  if [ "$got" = "$want" ] && (cd "$STATE" && eval "$check"); then
    pass=$((pass + 1)); echo "ok   $name"
  else
    fail=$((fail + 1)); echo "FAIL $name (exit $got, want $want)"
    sed 's/^/     /' "$STATE/out" "$STATE/calls"
  fi
}

printf 'boom: CVE-2026-0001\n' > "$work/summary.txt"

run_case first-failure 0 '[]' '[]' \
  'grep -qx "POST labels" calls && [ "$(jq "[.[]|select(.state==\"open\")]|length" issues.json)" = 1 ] && jq -r ".[0].body" issues.json | grep -q "CVE-2026-0001" && jq -r ".[0].body" issues.json | grep -q "runs/7"' \
  -- --result failure --summary-file "$work/summary.txt"
run_case label-exists 0 '[]' '[{"id":3,"name":"ci-failure"}]' \
  '! grep -qx "POST labels" calls && grep -qx "POST issues" calls' \
  -- --result failure
run_case repeat-failure 0 "$open_issue" '[]' \
  '! grep -qx "POST issues" calls && grep -qx "POST issues/5/comments" calls && grep -q "failed again" comments' \
  -- --result failure
run_case other-workflow-issue 0 "$other_issue" '[]' \
  'grep -qx "POST issues" calls && [ "$(jq "length" issues.json)" = 2 ]' \
  -- --result failure
run_case success-closes 0 "$open_issue" '[]' \
  'grep -qx "PATCH issues/5" calls && grep -q "passed" comments && ! grep -q CVE comments && [ "$(jq -r ".[0].state" issues.json)" = closed ]' \
  -- --result success --summary-file "$work/summary.txt"
run_case success-no-issue 0 '[]' '[]' \
  '! grep -q "^POST\|^PATCH" calls' \
  -- --result success
run_case cancelled 0 "$open_issue" '[]' \
  '[ ! -s calls ]' \
  -- --result cancelled
run_case api-error 1 '[]' '[]' \
  'grep -q "HTTP 500" out' \
  -- --result failure
run_case bad-result 64 '[]' '[]' \
  '[ ! -s calls ]' \
  -- --result maybe
run_case token-in-header-only 0 '[]' '[]' \
  'grep -qx "Authorization: token s3cret-token" auth && ! grep -q s3cret calls out' \
  -- --result failure

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
