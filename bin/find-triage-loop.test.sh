#!/usr/bin/env bash
# Test for bin/find-triage-loop.sh. Run it from anywhere:  bin/find-triage-loop.test.sh
# It builds two throwaway checkouts of one repository, so it needs no session tools.
set -uo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
SCRIPT="$REPO/bin/find-triage-loop.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
TMP=$(cd "$TMP" && pwd -P)

# Two checkouts of the same repository, and a different repository.
for d in projA projB other; do
    mkdir -p "$TMP/$d"
    git -C "$TMP/$d" init -q
done
git -C "$TMP/projA" remote add origin ssh://git@git.example.test/o/r.git
git -C "$TMP/projB" remote add origin https://git.example.test/o/r.git
git -C "$TMP/other" remote add origin https://git.example.test/o/other.git
mkdir -p "$TMP/projA/.claude/worktrees/bed-1"

T=$'\t'
pass=0 fail=0
check() { # name, expected stdout, expected stderr, actual stdout, actual stderr
    if [ "$2" = "$4" ] && [ "$3" = "$5" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $1: stdout '$4' (want '$2'), stderr '$5' (want '$3')"
    fi
}
check_bad() { # name: the last run must exit 3 and warn on stderr
    if [ "$rc" = 3 ] && [ -n "$err" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $1: exit '$rc', stderr '$err' (want exit 3 and a warning)"
    fi
}
run() { # root, then stdin from the rest of the lines
    out=$("$SCRIPT" "$1" 2>"$TMP/err" <<<"$2")
    rc=$?
    err=$(cat "$TMP/err")
}

# One match. Other sessions in the list do not match: wrong title, other repository.
run "$TMP/projA" "s1${T}$TMP/projA${T}Run the triage loop${T}main${T}2026-10-04T01:00:00Z
s2${T}$TMP/projA${T}Fix a bug${T}fix/x${T}2026-10-04T02:00:00Z
s3${T}$TMP/other${T}triage-loop${T}main${T}2026-10-04T03:00:00Z"
check "one match" "s1" "" "$out" "$err"

# No match.
run "$TMP/projA" "s2${T}$TMP/projA${T}Fix a bug${T}fix/x${T}2026-10-04T02:00:00Z
s3${T}$TMP/other${T}triage-loop${T}main${T}2026-10-04T03:00:00Z"
check "no match" "" "" "$out" "$err"

# Empty input.
run "$TMP/projA" ""
check "empty input" "" "" "$out" "$err"

# Two matches: the latest wins, and stderr says so. The title case differs.
run "$TMP/projA" "old${T}$TMP/projA${T}TRIAGE-LOOP${T}main${T}2026-10-04T01:00:00Z
new${T}$TMP/projA${T}/loop 30m /triage-loop${T}main${T}2026-10-04T05:00:00Z"
check "two matches" "new" "chose 1 of 2" "$out" "$err"

# A worktree session reduces to its project root. A branch match counts too.
run "$TMP/projA" "wt${T}$TMP/projA/.claude/worktrees/bed-1${T}Some title${T}chore/triage-loop-fix${T}2026-10-04T01:00:00Z"
check "worktree session" "wt" "" "$out" "$err"

# A caller inside a worktree reduces the same way.
run "$TMP/projA/.claude/worktrees/bed-1" "s1${T}$TMP/projA${T}triage loop${T}main${T}2026-10-04T01:00:00Z"
check "worktree caller" "s1" "" "$out" "$err"

# Another checkout of the same repository does not match: the slug is never the match.
run "$TMP/projA" "b1${T}$TMP/projB${T}triage-loop${T}main${T}2026-10-04T09:00:00Z"
check "other directory, same repository" "" "" "$out" "$err"

# A sibling with a longer name does not match on a path prefix.
mkdir -p "$TMP/projA-extra"
run "$TMP/projA" "p1${T}$TMP/projA-extra${T}triage-loop${T}main${T}2026-10-04T09:00:00Z"
check "prefix sibling" "" "" "$out" "$err"

# The default root comes from the current directory, reduced from a worktree path.
out=$(cd "$TMP/projA/.claude/worktrees/bed-1" && "$SCRIPT" 2>"$TMP/err" <<<"d1${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T01:00:00Z")
err=$(cat "$TMP/err")
# A bare directory with no .git of its own inside projA resolves to projA's toplevel.
check "default root" "d1" "" "$out" "$err"

# An archived session is skipped, even when it is the newest.
run "$TMP/projA" "old${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T01:00:00Z${T}false
arch${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T09:00:00Z${T}true"
check "archived skipped" "old" "" "$out" "$err"

# Only an archived session matches: print nothing.
run "$TMP/projA" "arch${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T09:00:00Z${T}true"
check "only archived" "" "" "$out" "$err"

# The chose-1-of-N count leaves out an archived session.
run "$TMP/projA" "a${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T01:00:00Z${T}false
b${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T02:00:00Z${T}False
c${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T03:00:00Z${T}true"
check "count skips archived" "b" "chose 1 of 2" "$out" "$err"

# JSON from list_sessions, piped with no change. Other entries do not match.
JSON='[
  {"sessionId":"j1","cwd":"'"$TMP"'/projA/.claude/worktrees/bed-1","title":"Triage loop 3","branch":"triage-loop-3-a90425","lastActivityAt":"2026-10-08T08:42:56.390Z","isArchived":false,"isRunning":true},
  {"sessionId":"j2","cwd":"'"$TMP"'/projA","title":"Fix a bug","branch":"fix/x","lastActivityAt":"2026-10-08T09:00:00Z","isArchived":false},
  {"sessionId":"j3","cwd":"'"$TMP"'/projA","title":"triage-loop","branch":"main","lastActivityAt":"2026-10-08T10:00:00Z","isArchived":true}
]'
run "$TMP/projA" "$JSON"
check "json array" "j1" "" "$out" "$err"
check "json exit" "0" "" "$rc" ""

# JSON with two matches: the latest wins. The sessions may sit in an object.
run "$TMP/projA" '{"sessions":[{"sessionId":"a","cwd":"'"$TMP"'/projA","title":"triage-loop","lastActivityAt":"1"},{"sessionId":"b","cwd":"'"$TMP"'/projA","title":"triage-loop","lastActivityAt":"2"}]}'
check "json object, two matches" "b" "chose 1 of 2" "$out" "$err"

# An empty JSON array is an empty result: no output, exit 0.
run "$TMP/projA" "[]"
check "json empty array" "" "" "$out" "$err"
check "json empty array exit" "0" "" "$rc" ""

# Malformed input: a warning on stderr and exit 3.
run "$TMP/projA" "this is not a session list"
check "malformed text stdout" "" "" "$out" ""
check_bad "malformed text"

# Too few tab-separated fields: the same warning.
run "$TMP/projA" "s1${T}$TMP/projA${T}triage-loop"
check_bad "short line"

# JSON that is not a session list: the same warning.
run "$TMP/projA" '{"error":"nope"}'
check_bad "json object"
run "$TMP/projA" '[not json'
check_bad "broken json"

# A failure-triage loop is not the triage loop, even when it is the newer one.
run "$TMP/projA" "tri${T}$TMP/projA${T}triage-loop${T}main${T}2026-10-04T01:00:00Z
fail${T}$TMP/projA${T}failure-triage loop${T}main${T}2026-10-04T09:00:00Z"
check "failure-triage title skipped" "tri" "" "$out" "$err"

# The same holds for its branch. A triage loop on a failure-triage branch still matches.
run "$TMP/projA" "tri${T}$TMP/projA${T}Triage loop${T}docs/failure-triage-full-auto${T}2026-10-04T01:00:00Z
fail${T}$TMP/projA${T}Sweep${T}failure-triage-loop-a1b2c3${T}2026-10-04T09:00:00Z"
check "failure-triage branch skipped" "tri" "" "$out" "$err"

echo "find-triage-loop.test:$pass passed, $fail failed"
[ "$fail" -eq 0 ]
