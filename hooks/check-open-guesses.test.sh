#!/usr/bin/env bash
# Table test for check-open-guesses.sh. Each row builds a transcript from assistant messages, runs
# the hook, and checks the verdict: "block" or "pass".
# Run it from anywhere:  hooks/check-open-guesses.test.sh
#
# Needs jq. It exits 2 without jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-open-guesses.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-open-guesses.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0 n=0
say() { jq -cn --arg t "$1" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'; }
feedback() { jq -cn --arg t "$1" '{type:"user",isMeta:true,message:{content:("Stop hook feedback:\n" + $t)}}'; }
run() {  # $1 = transcript file, $2 = extra JSON merged into the stdin object
    local extra=${2:-}
    jq -cn --arg p "$1" --argjson x "${extra:-{\}}" '{transcript_path:$p,stop_hook_active:false} + $x' | bash "$HOOK"
}
check() {  # $1 = name, $2 = expected, $3 = actual output
    local got=pass
    n=$((n + 1))
    [ -z "$3" ] || got=$(printf '%s' "$3" | jq -r '.decision // "other"')
    if [ "$got" = "$2" ]; then pass=$((pass + 1)); else
        fail=$((fail + 1))
        echo "FAIL row $n: $1 (want $2, got $got)"
    fi
}
row() {  # $1 = name, $2 = expected, then one assistant message for each further argument
    local name=$1 want=$2 m f="$TMP/t.jsonl"
    shift 2
    : >"$f"
    for m in "$@"; do say "$m" >>"$f"; done
    check "$name" "$want" "$(run "$f")"
}

# Each of these is a guess or an unchecked claim.
row "probably" block "The runner was probably out of memory."
row "likely cause" block "Likely cause: two checklist runs at the same time."
row "I think" block "I think the socket is mirrored."
row "I assume" block "I assume the token has write access."
row "not sure" block "I am not sure that the cache key holds the branch."
row "has not been checked" block "The retry path has not been checked."
row "I did not check" block "I didn't check the deploy workflow on the mirror."
row "a curly apostrophe" block "I haven’t verified the pin order."
row "assumed value" block "The holding force of 6 N is assumed."
row "should fix" block "The longer timeout should fix the flaky test."
row "suggests that" block "That suggests that the copper rule breaks the route."
row "an older message still counts" block "The crash is probably a stale lock file." "I renamed the helper." "Done."

# None of these is a guess.
row "a clean report" pass "I fixed the bug and ran the tests. All 14 pass."
row "a state report" pass "CI has not finished. I have not merged it, and I haven't started the next one."
row "an action not taken" pass "I didn't open a pull request or merge anything."
row "a question" pass "Is it probably the cache?"
row "a reason why it cannot" pass "I cannot confirm the memory guess, because the runner log is gone."
row "a statement about the user" pass "You haven't checked the new layout yet."
row "a user decision" pass "Which pin to use is your call, and it is not tested."
row "a fenced block" pass $'Done.\n```\nprobably a stale lock\n```'
row "a quoted line" pass $'Done.\n> The log says it is probably a stale lock.'
row "a phrase in quotes" pass 'The rule now matches the word "probably" in a report.'
row "a resource that could be resumed" pass "Neither worker could be resumed after the restart."

# A later message settles a guess.
row "confirmed later" pass "The crash is probably a stale lock file." "Confirmed: a stale lock file caused the crash."
row "ruled out later" pass "I think the socket is mirrored." "I checked the drawing and ruled out a mirrored socket."
row "cannot, said later" pass "The runner was probably out of memory." "I cannot test the runner memory guess, because the log is gone."
row "an unrelated confirm does not settle" block "The crash is probably a stale lock file." "Confirmed: the branch name passes the lint."
row "a second guess does not settle" block "The crash is probably a stale lock file." "The stale lock file is likely from the old run."

# The window starts after the last block of this hook, so a guess is flagged one time.
f="$TMP/w.jsonl"
{ say "The crash is probably a stale lock file."; feedback "[open-guesses] This session states these"; say "Done."; } >"$f"
check "a flagged guess is not flagged again" pass "$(run "$f")"
say "The fix probably holds on macOS too." >>"$f"
check "a new guess after the block is flagged" block "$(run "$f")"
{ say "The crash is probably a stale lock file."; feedback "The report names work that a test can prove"; } >"$f"
check "a block of another hook does not move the window" block "$(run "$f")"

# The last message can be missing from the transcript at stop time.
: >"$f"
check "the last message alone" block "$(run "$f" '{"last_assistant_message":"The port is probably taken."}')"

# Plumbing. Each of these passes.
say "The port is probably taken." >"$f"
check "second stop" pass "$(run "$f" '{"stop_hook_active":true}')"
check "subagent" pass "$(run "$f" '{"agent_id":"a1"}')"
check "coordinator" pass "$(AGENT_STANDARDS_COORDINATOR=1 run "$f")"
check "no transcript" pass "$(run "$TMP/none")"
check "bad stdin" pass "$(printf 'not json' | bash "$HOOK")"
printf 'not json\n' >"$f"
check "bad transcript" pass "$(run "$f")"

# The block message names the item and the three answers.
say "The port is probably taken." >"$f"
reason=$(run "$f" | jq -r '.reason // empty')
n=$((n + 1))
if [[ "$reason" == *"[open-guesses]"* && "$reason" == *"The port is probably taken."* && "$reason" == *"rule it out"* && "$reason" == *"why you cannot"* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL row $n: block message"
fi

echo "check-open-guesses.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
