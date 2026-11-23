#!/usr/bin/env bash
# Table test for check-named-work.sh. Each row feeds the hook a Stop event with a report text,
# and checks the verdict: "block" when the hook holds the stop, "pass" when it says nothing,
# "notice" when it lets the stop pass and prints one line.
# Run it from anywhere:  hooks/check-named-work.test.sh
#
# Needs jq. It exits 2 without jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-named-work.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-named-work.sh"

pass=0 fail=0 n=0
verdict() {  # $1 = report text, $2 = stop_hook_active
    local input out
    input=$(jq -cn --arg t "$1" --argjson a "$2" '{stop_hook_active:$a,last_assistant_message:$t}')
    out=$(bash "$HOOK" <<<"$input")
    if [ -z "$out" ]; then echo pass; return 0; fi
    printf '%s' "$out" | jq -r 'if .decision then .decision elif .systemMessage then "notice" else "other" end'
}
row() {  # $1 = name, $2 = expected, $3 = text, $4 = stop_hook_active (default false)
    n=$((n + 1))
    local got
    got=$(verdict "$3" "${4:-false}")
    if [ "$got" = "$2" ]; then pass=$((pass + 1)); else
        fail=$((fail + 1))
        echo "FAIL row $n: $1 (want $2, got $got)"
    fi
}

# The three cases of issue 312.
row "named checkable work blocks" block "Speed is not measured. The scoped token waits on issue 398."
row "a decision item passes" pass "Which backend to use needs a decision from you, and it is not measured yet."
row "the second stop passes with one line" notice "Speed is not measured." true

# A coordinator opts out (issue 552).
n=$((n + 1))
got=$(AGENT_STANDARDS_COORDINATOR=1 bash "$HOOK" <<<'{"stop_hook_active":false,"last_assistant_message":"Speed is not measured."}')
if [ -z "$got" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: coordinator opt-out (want pass)"; fi

# More phrases that block.
row "not checked blocks" block "Edge cases are not checked."
row "a follow-up blocks" block "The cache path is a follow-up."
row "needs a test blocks" block "The retry path needs a test."
row "untested blocks" block "The parser change is untested."

# Phrases that pass.
row "your call passes" pass "Run the load test now or later? Your call. It is not run yet."
row "up to you passes" pass "A follow-up on naming is up to you."
row "a denial passes" pass "There is no follow-up."
row "a clean report passes" pass "I fixed the bug and ran the tests. All pass."
row "a fenced block is skipped" pass $'Done.\n```\nnot measured\n```'
row "second stop with a clean report is silent" pass "Done." true

# Block message content.
n=$((n + 1))
out=$(bash "$HOOK" <<<"$(jq -cn '{stop_hook_active:false,last_assistant_message:"Speed is not measured."}')")
reason=$(printf '%s' "$out" | jq -r '.reason // empty')
if [[ "$reason" == *"task list"* && "$reason" == *"dangling task"* && "$reason" == *"Speed is not measured."* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL row $n: block message must name the item and the task list"
fi

# Plumbing.
n=$((n + 1))
out=$(printf 'not json' | bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: bad stdin must pass"; fi
n=$((n + 1))
out=$(jq -cn '{agent_id:"a1",stop_hook_active:false,last_assistant_message:"Not measured."}' | bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: subagent stop must pass"; fi

echo "check-named-work.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
