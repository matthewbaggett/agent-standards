#!/usr/bin/env bash
# Test for metatron.sh. Each case runs in a scratch repository with one extra worktree.
# Run it from anywhere:  bin/metatron.test.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
M="$HERE/metatron.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset METATRON_DIR

pass=0 fail=0
check() {  # $1 = name, $2 = want, $3 = got
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (want $2, got $3)"; fi
}

repo="$TMP/repo"
git init -q "$repo"
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m first
git -C "$repo" worktree add -q "$TMP/wt" -b side

cd "$repo" || exit 1
check "empty list" "" "$("$M" list)"
check "first id" q1 "$("$M" add --from a --ask 'Close it?' --option Yes --option No)"
check "same open text gives the same id" q1 "$("$M" add --from b --ask 'Close it?')"
cd "$TMP/wt" || exit 1
check "a worktree adds to the same queue" q2 "$("$M" add --from b --ask 'Publish it?' --urgency high --guarded)"
check "both checkouts share one file" "$repo/.git/metatron/queue.jsonl" "$("$M" path)"
cd "$repo" || exit 1
check "git does not see the queue" "" "$(git status --porcelain)"
check "high urgency comes first" "q2 q1" "$("$M" list | cut -f1 | tr '\n' ' ' | sed 's/ $//')"
check "guarded is kept" true "$("$M" show q2 | jq -r .guarded)"
check "options are kept" 'Yes,No' "$("$M" show q1 | jq -r '.options | join(",")')"

"$M" answer q1 --text 'No, keep it'
check "answer is stored" 'No, keep it' "$("$M" show q1 | jq -r .answer)"
check "answered leaves the open list" q2 "$("$M" list | cut -f1)"
check "answered list" q1 "$("$M" list answered | cut -f1)"
"$M" close q2 --reason settled
check "closed leaves the open list" "" "$("$M" list)"
check "all list keeps both" 2 "$("$M" list all | wc -l | tr -d ' ')"
check "ids are not used again" q3 "$("$M" add --from a --ask 'Close it?')"

"$M" answer q9 --text x >/dev/null 2>&1
check "unknown id" 1 $?
"$M" add --from a >/dev/null 2>&1
check "add without text" 64 $?
"$M" add --from a --ask x --urgency now >/dev/null 2>&1
check "bad urgency" 64 $?

for i in 1 2 3 4 5 6 7 8; do "$M" add --from p --ask "parallel $i" >/dev/null & done
wait
check "parallel adds keep every row" 8 "$("$M" list | grep -c parallel)"
check "parallel adds use distinct ids" 11 "$("$M" list all | cut -f1 | sort -u | wc -l | tr -d ' ')"

METATRON_DIR="$TMP/other" "$M" add --from a --ask elsewhere >/dev/null
check "METATRON_DIR moves the queue" 1 "$(wc -l <"$TMP/other/queue.jsonl" | tr -d ' ')"

echo "metatron: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
