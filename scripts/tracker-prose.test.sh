#!/usr/bin/env bash
# Test table for lint-tracker-prose.yml's scripts: scripts/tracker-prose-skip.sh and
# scripts/tracker-prose-flag.sh.
#
# The skip cases give the skip script an event payload and check the word it prints. The flag
# cases put a stub `curl` first on PATH. The stub plays a small Forgejo that keeps one issue's
# comments in a JSON file.
#
# Usage: scripts/tracker-prose.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
skip="$here/tracker-prose-skip.sh"
flag="$here/tracker-prose-flag.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# --- Skip cases -------------------------------------------------------------------------------

claim='⏳ claim host=bloop session=c1d06c26-1454-4752-9518-6aa06de79bf6 pid=81392 since=2026-09-27T09:08:28Z'

# skip_case <name> <expected word> <event json>
skip_case() {
  local name="$1" want="$2" got
  printf '%s' "$3" > "$work/event.json"
  got=$("$skip" "$work/event.json")
  if [ "$got" = "$want" ]; then ok "$name"; else bad "$name" "want '$want', got '$got'"; fi
}

comment_event() { jq -n --arg b "$1" '{comment: {id: 7, body: $b}, issue: {number: 3}}'; }

skip_case "a claim line is skipped" claim "$(comment_event "$claim")"
skip_case "a claim line with unknown fields is skipped" claim \
  "$(comment_event '⏳ claim host=bloop session=? pid=? since=2026-09-27T09:08:28Z')"
skip_case "a claim line with more lines under it is skipped" claim \
  "$(comment_event "$claim"$'\n\nTaking this one.')"
skip_case "a normal comment is linted" lint \
  "$(comment_event 'I think that we should maybe utilize a different approach here, perhaps.')"
skip_case "a comment that quotes a claim line further down is linted" lint \
  "$(comment_event "The old claim was:"$'\n'"$claim")"
skip_case "a claim prefix with no space after the emoji is linted" lint \
  "$(comment_event '⏳claim host=bloop session=? pid=? since=?')"
skip_case "an indented claim prefix is linted" lint "$(comment_event " $claim")"
skip_case "the word claim with no emoji is linted" lint "$(comment_event 'claim host=bloop')"
skip_case "a flag comment is skipped" flag \
  "$(comment_event $'<!-- lint-tracker-prose:comment-5 -->\n\nThis text doesn\'t pass the check.')"
skip_case "a flag comment for a claim line is skipped as a flag" flag \
  "$(comment_event $'<!-- lint-tracker-prose:comment-5 -->\n\n'"$claim")"
skip_case "a PR body event is linted" lint '{"pull_request": {"number": 3, "body": "Some text."}}'

# --- Flag cases -------------------------------------------------------------------------------

mkdir -p "$work/bin"
cat > "$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
method=GET data="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -d) data="$2"; shift 2 ;;
    -H) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
path="${url#*/api/v1/repos/o/r/}"
printf '%s %s\n' "$method" "$path" >> "$STATE/calls"
db="$STATE/comments.json"
case "$method $path" in
  "GET issues/3/comments") cat "$db" ;;
  "GET issues/comments/"*)
    jq -e --argjson id "${path##*/}" '.[] | select(.id == $id)' "$db" || { echo "404" >&2; exit 22; } ;;
  "POST issues/3/comments")
    jq --argjson c "$data" '. + [$c + {id: ((map(.id) | max) + 1)}]' "$db" > "$STATE/t" && mv "$STATE/t" "$db" ;;
  "PATCH issues/comments/"*)
    jq --argjson id "${path##*/}" --argjson c "$data" 'map(if .id == $id then . + $c else . end)' "$db" \
      > "$STATE/t" && mv "$STATE/t" "$db" ;;
  "DELETE issues/comments/"*)
    jq --argjson id "${path##*/}" 'map(select(.id != $id))' "$db" > "$STATE/t" && mv "$STATE/t" "$db" ;;
  *) echo "stub: no route for $method $path" >&2; exit 22 ;;
esac
STUB
chmod +x "$work/bin/curl"

export PATH="$work/bin:$PATH" FORGEJO_TOKEN=t API_URL=https://forge.test/api/v1/repos/o/r ISSUE_NUMBER=3

# flag_case <name> <comments json> <check: a jq filter on the comments after the run> -- <args>
flag_case() {
  local name="$1" comments="$2" check="$3"
  shift 4
  STATE="$work/state-$pass-$fail"
  export STATE
  mkdir -p "$STATE"
  printf '%s' "$comments" > "$STATE/comments.json"
  if ! "$flag" "$@" > "$STATE/out" 2>&1; then
    bad "$name" "the script failed: $(cat "$STATE/out")"
    return
  fi
  if jq -e "$check" "$STATE/comments.json" > /dev/null; then
    ok "$name"
  else
    bad "$name" "comments after the run: $(jq -c . "$STATE/comments.json")"
  fi
}

m() { printf '<!-- lint-tracker-prose:%s -->\\n\\nThis text doesn'"'"'t pass the check.' "$1"; }

live_and_stale="[
  {\"id\": 10, \"body\": \"A normal comment.\"},
  {\"id\": 11, \"body\": \"$(m comment-10)\"},
  {\"id\": 12, \"body\": \"$(m comment-99)\"},
  {\"id\": 13, \"body\": \"$(m pr)\"},
  {\"id\": 14, \"body\": \"This text doesn't pass the check. An old flag, with no marker.\"}
]"

flag_case "prune deletes the flag of a deleted comment" "$live_and_stale" \
  'map(.id) | index(12) == null' -- prune
flag_case "prune keeps the flag of a live comment" "$live_and_stale" \
  'map(.id) | index(11) != null' -- prune
flag_case "prune keeps the flag of the PR body" "$live_and_stale" \
  'map(.id) | index(13) != null' -- prune
flag_case "prune leaves a flag with no marker alone" "$live_and_stale" \
  'map(.id) | index(14) != null' -- prune
flag_case "prune with no flags changes nothing" '[{"id": 10, "body": "Hi."}]' \
  'length == 1' -- prune

printf 'line 1: a finding.\n' > "$work/findings.md"
flag_case "a normal failing comment still flags" '[{"id": 10, "body": "Bad text."}]' \
  'map(select(.body | startswith("<!-- lint-tracker-prose:comment-10 -->"))) | length == 1' \
  -- upsert comment-10 "$work/findings.md"
flag_case "clear on a claim line deletes the flag it drew before" \
  "[{\"id\": 20, \"body\": \"claim\"}, {\"id\": 21, \"body\": \"$(m comment-20)\"}]" \
  'map(.id) == [20]' -- clear comment-20

echo
echo "tracker-prose.test: $pass passed, $fail failed."
[ "$fail" -eq 0 ]
