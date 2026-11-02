#!/usr/bin/env bash
# Table test for remind-tasklist.sh. Each row feeds PostToolUse events to the hook, one
# session at a time, and checks whether the last call got a reminder. Run it from anywhere:
#   hooks/remind-tasklist.test.sh
#
# Needs jq. It exits 2 when jq is missing.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "remind-tasklist.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/remind-tasklist.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export TASKLIST_REMIND_DIR="$TMP"
export TASKLIST_REMIND_AFTER=3

pass=0 fail=0

# call <session> <tool>: print the hook's output for one event.
call() {
    jq -cn --arg s "$1" --arg t "$2" '{session_id:$s,tool_name:$t,tool_input:{}}' | "$HOOK"
}

# row <name> <want: remind|quiet> <session> <tool>: run one call and check it.
row() {
    local out got
    out=$(call "$3" "$4"; echo "rc=$?")
    if printf '%s' "$out" | grep -q 'additionalContext'; then got=remind; else got=quiet; fi
    if ! printf '%s' "$out" | grep -q 'rc=0$'; then got="exit-not-0"; fi
    if [ "$got" = "$2" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); echo "FAIL $1: want=$2 got=$got  $out"
    fi
}

# The reminder comes at the limit, then the count starts again.
row "call 1 is quiet"          quiet  a Bash
row "call 2 is quiet"          quiet  a Read
row "call 3 reminds"           remind a Edit
row "the count starts again"   quiet  a Bash
row "call 2 after a reminder"  quiet  a Bash
row "call 3 reminds again"     remind a Bash

# A change to the list resets the count. Each of the three tools counts as a change.
for t in TodoWrite TaskCreate TaskUpdate; do
    row "$t: before"  quiet a Bash
    row "$t: before"  quiet a Bash
    row "$t: resets"  quiet a "$t"
    row "$t: after 1" quiet a Bash
    row "$t: after 2" quiet a Bash
    row "$t: after 3" remind a Bash
done

# A read of the list is a call like any other. It doesn't reset the count.
row "read: 1"     quiet  b Bash
row "read: 2"     quiet  b TaskList
row "read: 3"     remind b TaskGet

# Sessions count apart.
row "session c: 1" quiet c Bash
row "session d: 1" quiet d Bash
row "session c: 2" quiet c Bash
row "session d: 2" quiet d Bash
row "session c: 3" remind c Bash

# The reminder never blocks, and a bad event stays silent.
out=$(printf 'not json' | "$HOOK"; echo "rc=$?")
if [ "$out" = "rc=0" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL junk input: $out"; fi
out=$(printf '{}' | "$HOOK"; echo "rc=$?")
if [ "$out" = "rc=0" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL empty event: $out"; fi

# The limit comes from the environment. A bad value falls back to 12.
out=""
for _ in $(seq 1 11); do out=$(TASKLIST_REMIND_AFTER=abc call e Bash); done
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL bad limit: call 11 reminded"; fi
out=$(TASKLIST_REMIND_AFTER=abc call e Bash)
if printf '%s' "$out" | grep -q additionalContext; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL bad limit: call 12 did not remind"; fi

# The reminder is valid hook output for a PostToolUse event.
out=$(call f Bash; call f Bash; call f Bash)
if jq -e '.hookSpecificOutput.hookEventName == "PostToolUse" and (.hookSpecificOutput.additionalContext | test("Update it now"))' <<<"$out" >/dev/null 2>&1; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL output shape: $out"
fi

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
