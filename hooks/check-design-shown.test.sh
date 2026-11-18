#!/usr/bin/env bash
# Table test for check-design-shown.sh. Each row feeds the hook a Stop event with a report text,
# and checks the verdict: "block" when the hook holds the stop, "pass" when it says nothing.
# Run it from anywhere:  hooks/check-design-shown.test.sh
#
# Needs jq. It exits 2 without jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-design-shown.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-design-shown.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0 n=0
verdict() {  # $1 = report text, $2 = transcript path (optional)
    local input
    input=$(jq -cn --arg t "$1" --arg p "${2:-}" \
        '{stop_hook_active:false,last_assistant_message:$t,transcript_path:$p}')
    bash "$HOOK" <<<"$input" | jq -r '.decision // "pass"' 2>/dev/null
    return 0
}
row() {  # $1 = name, $2 = expected, $3 = text, $4 = transcript path (optional)
    n=$((n + 1))
    local got
    got=$(verdict "$3" "${4:-}")
    [ -n "$got" ] || got=pass
    if [ "$got" = "$2" ]; then pass=$((pass + 1)); else
        fail=$((fail + 1))
        echo "FAIL row $n: $1 (want $2, got $got)"
    fi
}

NL=$'\n'
FENCE='```'

# The failure case
row "link only blocks" block "The design is in PR 125. Please approve the design."
row "link and path block" block "I wrote docs/design.md and opened [PR 125](https://git.grey.ooo/x/y/pulls/125). OK to build?"
row "links in a list add no body" block "Please approve the design:${NL}- [doc](https://x/a)${NL}- [pr](https://x/b)"

# Design shown
row "three list lines pass" pass "Design for the hook. Please approve it.${NL}- Read the last message.${NL}- Find an ask line.${NL}- Block once if no body."
row "table passes" pass "Approve this design?${NL}| Part | Choice |${NL}|---|---|${NL}| Trigger | Stop hook |${NL}| Test | Table |${NL}| Docs | One page |"
row "separator row alone is no body" block "Approve this design?${NL}| Part | Choice |${NL}|---|---|"
row "fenced diagram passes" pass "Please approve the design.${NL}${FENCE}${NL}a -> b${NL}b -> c${NL}c -> d${NL}${FENCE}"
row "short fence blocks" block "Please approve the design.${NL}${FENCE}${NL}a -> b${NL}${FENCE}"

# No ask
row "no ask passes" pass "I opened PR 125 with the design doc."
row "design word without ask passes" pass "The design uses a Stop hook."
row "ask without design passes" pass "Please approve the merge."

# A rendered picture in this turn
T="$TMP/with-widget.jsonl"
{
    jq -cn '{type:"user",message:{content:"design it"}}'
    jq -cn '{type:"assistant",message:{content:[{type:"tool_use",name:"mcp__visualize__show_widget",input:{}}]}}'
    jq -cn '{type:"user",message:{content:[{type:"tool_result",content:"ok"}]}}'
} >"$T"
row "widget in this turn passes" pass "Please approve the design in PR 125." "$T"
T2="$TMP/old-widget.jsonl"
{
    jq -cn '{type:"assistant",message:{content:[{type:"tool_use",name:"mcp__visualize__show_widget",input:{}}]}}'
    jq -cn '{type:"user",message:{content:"now do the next thing"}}'
    jq -cn '{type:"assistant",message:{content:[{type:"tool_use",name:"Bash",input:{}}]}}'
} >"$T2"
row "widget in an older turn blocks" block "Please approve the design in PR 125." "$T2"

# Hook plumbing
n=$((n + 1))
out=$(jq -cn '{stop_hook_active:true,last_assistant_message:"Please approve the design in PR 125."}' | bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: repeat stop must pass"; fi
n=$((n + 1))
out=$(printf 'not json' | bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: bad stdin must pass"; fi
n=$((n + 1))
out=$(jq -cn '{stop_hook_active:false,agent_id:"a1",last_assistant_message:"Please approve the design."}' | bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: subagent stop must pass"; fi

echo "check-design-shown.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
