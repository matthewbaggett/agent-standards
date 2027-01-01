#!/usr/bin/env bash
# Table test for clearinghouse-no-ask.sh. Each row sends one tool call with a transcript, and
# names the expected decision.
# Run it from anywhere:  hooks/clearinghouse-no-ask.test.sh
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "clearinghouse-no-ask.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOOK="$HERE/clearinghouse-no-ask.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
pass=0
fail=0

title() { jq -cn --arg t "$1" '{type: "custom-title", customTitle: $t, sessionId: "s"}'; }
agent() { jq -cn --arg t "$1" '{type: "agent-name", agentName: $t, sessionId: "s"}'; }

{ title "Dev session"; agent "Desk: clearinghouse"; } >"$TMP/room"
{ title "Desk: clearinghouse"; title "Desk: lead"; } >"$TMP/moved"
{ title "Desk: lead"; jq -cn '{type: "user", message: {content: "the Desk: clearinghouse"}}'; } >"$TMP/lead"
: >"$TMP/untitled"

# row <name> <deny|pass> <transcript> <tool> [tool_input]
row() {
    local name="$1" want="$2" transcript="$3" tool="$4" in="${5:-}" out got=pass
    [ -n "$in" ] || in='{}'
    out=$(jq -cn --arg p "$transcript" --arg t "$tool" --argjson i "$in" \
        '{transcript_path: $p, tool_name: $t, tool_input: $i}' | bash "$HOOK")
    [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null)" = deny ] && got=deny
    if [ "$got" = "$want" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $name: want $want, got $got"
    fi
}

S=mcp__ccd_session__start_session
W=mcp__ccd_turn__wrap_up

row "a clearinghouse asks with buttons" deny "$TMP/room" AskUserQuestion
row "a clearinghouse asks for plan approval" deny "$TMP/room" ExitPlanMode
row "a clearinghouse offers a session" deny "$TMP/room" "$S" '{"initiation":"offer"}'
row "a clearinghouse starts a room session" pass "$TMP/room" "$S" '{"initiation":"user_asked"}'
row "a clearinghouse puts an ask in the box" deny "$TMP/room" "$W" '{"recap":"r","ask":"Merge?"}'
row "a clearinghouse puts a button in the box" deny "$TMP/room" "$W" '{"recap":"r","actions":[{"action":"archive"}]}'
row "a clearinghouse marks itself blocked" deny "$TMP/room" "$W" '{"recap":"r","blocked":true}'
row "a clearinghouse writes a recap" pass "$TMP/room" "$W" '{"recap":"r"}'
row "a clearinghouse runs a command" pass "$TMP/room" Bash '{"command":"ls"}'
row "a lead asks" pass "$TMP/lead" AskUserQuestion
row "a session that took another role asks" pass "$TMP/moved" AskUserQuestion
row "a session with no title asks" pass "$TMP/untitled" AskUserQuestion
row "a missing transcript fails open" pass "$TMP/none" AskUserQuestion

got=$(bash "$HOOK" <<<'not json')
if [ -z "$got" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL bad input: want no output"; fi

echo "clearinghouse-no-ask.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
