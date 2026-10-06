#!/usr/bin/env bash
# Table test for stop-recap.sh, and for how it sits beside triage-loop-stop.sh. Each row
# builds a small transcript and feeds a Stop event to a hook. A verdict is "block" or "pass".
# Run it from anywhere:  hooks/stop-recap.test.sh
#
# Rows cover the three turns of issue 265: a /triage-loop turn, a plain turn, and a
# /triage-loop turn whose report lacks a required line. For the last one, the recap hook
# must pass and the line hook must block with a message that names the line.
#
# Needs jq. It exits 2 when jq is missing.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "stop-recap.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
RECAP="$HERE/stop-recap.sh"
LINES="$HERE/triage-loop-stop.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
BASH_BIN=$(command -v bash)

pass=0 fail=0 n=0
tpos=0

cmd_turn() {
    tpos=$((tpos + 1))
    jq -cn --arg c "<command-message>triage-loop</command-message>
<command-name>/triage-loop</command-name>
<command-args>2 auto</command-args>" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
}
chat_turn() {
    tpos=$((tpos + 1))
    jq -cn --arg c "$1" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
}
say() {
    jq -cn --arg t "$1" '{type:"assistant",isSidechain:false,message:{role:"assistant",content:[{type:"text",text:$t}]}}'
}
tx() { local f="$TMP/$1"; shift; : >"$f"; local l; for l in "$@"; do printf '%s\n' "$l" >>"$f"; done; printf '%s' "$f"; }

# A long message with no short last paragraph. The recap hook blocks this on a plain turn.
LONG=$(printf 'This paragraph runs on and on with detail that nobody needs twice. %.0s' {1..12})
LOOP_REPORT="Main CI: 88a4e60 green https://git.grey.ooo/Grey.ooo/agent-standards/actions/runs/1

$LONG

Beads walked: 0-13"
NO_CI_REPORT="$LONG

Beads walked: 0-13"
NO_WALK_REPORT="Main CI: 88a4e60 green https://git.grey.ooo/Grey.ooo/agent-standards/actions/runs/1

$LONG"

# check <name> <expect> <hook> <transcript> [reason regex] [extra jq object]
check() {
    local name=$1 expect=$2 hook=$3 tr=$4 want=${5:-} extra=${6:-'{}'} input out got rc
    n=$((n + 1))
    input=$(jq -cn --arg p "$tr" --argjson x "$extra" '{session_id:"s",transcript_path:$p,stop_hook_active:false,hook_event_name:"Stop"} + $x')
    out=$(printf '%s' "$input" | "$BASH_BIN" "$hook" 2>/dev/null)
    rc=$?
    got=pass
    if [ -n "$out" ]; then
        if printf '%s' "$out" | jq -e --arg w "$want" '.decision == "block" and (.reason | test($w))' >/dev/null 2>&1; then
            got=block
        else
            got="bad-output:$out"
        fi
    fi
    if [ "$got" = "$expect" ] && [ "$rc" -eq 0 ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL %2d  %s: expected %s, got %s (exit %s)\n' "$n" "$name" "$expect" "$got" "$rc"
    fi
}

# --- Plain turn: the recap hook still works ---
T=$(tx p1 "$(chat_turn "Explain the hook.")" "$(say "$LONG")")
check "plain turn, long message, no short tail" block "$RECAP" "$T" "recap"

T=$(tx p2 "$(chat_turn "Explain the hook.")" "$(say "Short answer.")")
check "plain turn, short message" pass "$RECAP" "$T"

T=$(tx p3 "$(chat_turn "Explain the hook.")" "$(say "$LONG")")
check "plain turn, repeat stop" pass "$RECAP" "$T" "" '{"stop_hook_active":true}'

T=$(tx p4 "$(chat_turn "stop the recap please")" "$(chat_turn "Explain the hook.")" "$(say "$LONG")")
check "plain turn, user opted out" pass "$RECAP" "$T"

# --- Loop turn: no second recap turn ---
T=$(tx l1 "$(cmd_turn)" "$(say "$LOOP_REPORT")")
check "loop turn with both lines, recap hook" pass "$RECAP" "$T"
check "loop turn with both lines, line hook" pass "$LINES" "$T"

T=$(tx l2 "$(cmd_turn)" "$(say "$LONG")")
check "loop turn, long report, recap hook steps aside" pass "$RECAP" "$T"

# --- Loop turn with a missing line: recap passes, line hook blocks and names the line ---
T=$(tx m1 "$(cmd_turn)" "$(say "$NO_CI_REPORT")")
check "missing Main CI line, recap hook" pass "$RECAP" "$T"
check "missing Main CI line, line hook names it" block "$LINES" "$T" 'Main CI:'

T=$(tx m2 "$(cmd_turn)" "$(say "$NO_WALK_REPORT")")
check "missing Beads walked line, recap hook" pass "$RECAP" "$T"
check "missing Beads walked line, line hook names it" block "$LINES" "$T" 'Beads walked:'

# --- A turn after the loop turn is plain again ---
T=$(tx a1 "$(cmd_turn)" "$(say "$LOOP_REPORT")" "$(chat_turn "Explain the hook.")" "$(say "$LONG")")
check "plain turn after a loop turn" block "$RECAP" "$T" "recap"

# --- Fail-open ---
: >"$TMP/empty"
check "empty transcript" pass "$RECAP" "$TMP/empty"
check "missing transcript" pass "$RECAP" "$TMP/nope"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
