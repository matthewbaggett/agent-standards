#!/usr/bin/env bash
# Table test for triage-loop-stop.sh. Each row builds a small transcript, feeds the hook a
# Stop event for it, and checks the verdict: "block" when the hook holds the stop, "pass"
# when it says nothing. Run it from anywhere:  hooks/triage-loop-stop.test.sh
#
# The transcript rows copy the shape of a real Claude Code transcript (version 2.1.286): a
# command turn starts with a user entry that holds <command-message> and <command-name>. The
# skill body follows as a meta entry with no turnPosition. A message from a peer session is a
# meta entry with turnPosition. A tool result is a user entry that holds only tool_result
# blocks.
#
# Needs jq. It exits 2 when jq is missing, because every row would then pass for the wrong
# reason (the missing-jq row builds its own PATH).
#
# The fail-open rows pass a script text to `bash -c` in single quotes on purpose. The child
# shell expands the $ names, not this one.
# shellcheck disable=SC2016
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "triage-loop-stop.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/triage-loop-stop.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
BASH_BIN=$(command -v bash)

pass=0 fail=0
n=0

# --- Transcript builders. Each prints one JSONL line. ----------------------------
tpos=0
timer_use() {  # $1 = tool name, default CronList
    jq -cn --arg n "${1:-CronList}" '{type:"assistant",isSidechain:false,message:{role:"assistant",content:[{type:"tool_use",id:"t9",name:$n,input:{}}]}}'
}
# $1 = command name tag text, default /triage-loop. $2 = the args, default "2 auto". Each turn
# also prints a CronList call, so the timer check passes. Set NOTIMER=1 to leave it out.
cmd_turn() {
    local name=${1:-/triage-loop} args=${2:-2 auto}
    tpos=$((tpos + 1))
    jq -cn --arg c "<command-message>triage-loop</command-message>
<command-name>$name</command-name>
<command-args>$args</command-args>" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
    [ -n "${NOTIMER:-}" ] || timer_use
}
chat_turn() {  # $1 = text
    tpos=$((tpos + 1))
    jq -cn --arg c "$1" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
}
peer_turn() {  # a heartbeat from a worker: a meta entry that carries turnPosition
    tpos=$((tpos + 1))
    jq -cn --arg c "Another Claude session sent a message:
<agent-message from=\"a1\">Running the gate</agent-message>" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,isMeta:true,origin:{kind:"peer"},message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
}
skill_body() {  # the skill text injected after a command: meta, no turnPosition
    jq -cn '{type:"user",isSidechain:false,isMeta:true,message:{role:"user",content:[{type:"text",text:"Base directory for this skill: /x"}]}}'
}
tool_use() {
    jq -cn '{type:"assistant",isSidechain:false,message:{role:"assistant",content:[{type:"tool_use",id:"t1",name:"Bash",input:{}}]}}'
}
tool_result() {
    jq -cn '{type:"user",isSidechain:false,message:{role:"user",content:[{type:"tool_result",tool_use_id:"t1",content:"ok"}]}}'
}
say() {  # $1 = assistant text
    jq -cn --arg t "$1" '{type:"assistant",isSidechain:false,message:{role:"assistant",content:[{type:"text",text:$t}]}}'
}
side_say() {  # a subagent's message, in a sidechain
    jq -cn --arg t "$1" '{type:"assistant",isSidechain:true,message:{role:"assistant",content:[{type:"text",text:$t}]}}'
}

BACKLOG='Backlog: 66 open, 12 no milestone, 5 blocked, 2 claimed, full read 2026-10-06T10:00Z'
REPORT_BODY='Main CI: 88a4e60 green https://git.grey.ooo/Grey.ooo/agent-standards/actions/runs/1
Backlog: 66 open, 12 no milestone, 5 blocked, 2 claimed, full read 2026-10-06T10:00Z

## Waiting room
Nobody waits.

## The beads
- Bead 5: nothing
- Bead 6: nothing

## Next round
Back in 30 minutes.'
TABLE='| Bed | Issue | PR | Description | Status | CI | Updated |
|---|---|---|---|---|---|---|
| 1 | #224 | #230 | Stop hook | Running the gate | 3/5 | 2m |'

# run <name> <expect> <transcript-file> [extra jq object merged into the input]
# expect is "block" or "pass".
run() {
    local name=$1 expect=$2 tr=$3 extra=${4:-'{}'} input out got
    n=$((n + 1))
    input=$(jq -cn --arg p "$tr" --argjson x "$extra" '{session_id:"s",transcript_path:$p,stop_hook_active:false,hook_event_name:"Stop"} + $x')
    out=$(printf '%s' "$input" | "$BASH_BIN" "$HOOK" 2>/dev/null)
    local rc=$?
    got=pass
    if [ -n "$out" ]; then
        printf '%s' "$out" | jq -e '.decision == "block" and (.reason | test("ROUND.md")) and (.reason | test("Beads walked:"))' >/dev/null 2>&1 && got=block || got="bad-output:$out"
    fi
    if [ "$got" = "$expect" ] && [ "$rc" -eq 0 ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL %2d  %s: expected %s, got %s (exit %s)\n' "$n" "$name" "$expect" "$got" "$rc"
    fi
}

# tx <file> <line>...: write one transcript.
tx() { local f="$TMP/$1"; shift; : >"$f"; local l; for l in "$@"; do printf '%s\n' "$l" >>"$f"; done; printf '%s' "$f"; }

# --- A /triage-loop turn ----------------------------------------------------------
T=$(tx a1 "$(cmd_turn)" "$(skill_body)" "$(tool_use)" "$(tool_result)" "$(say "$REPORT_BODY
Beads walked: 0-13")")
run "round report with the line" pass "$T"

T=$(tx a2 "$(cmd_turn)" "$(skill_body)" "$(tool_use)" "$(tool_result)" "$(say "$REPORT_BODY")")
run "round report without the line" block "$T"

T=$(tx a3 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: 0-13
Next interval 30 minutes.")")
run "the line is not the last line" block "$T"

T=$(tx a4 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: none")")
run "the line names no bead" block "$T"

T=$(tx a5 "$(cmd_turn)" "$(say "$REPORT_BODY
**Beads walked:** 0, 1, 2, 3")")
run "the line with Markdown marks" pass "$T"

NO_CI_BODY='## Waiting room
Nobody waits.

## The beads
- Bead 5: nothing

## Next round
Back in 30 minutes.'

T=$(tx a5b "$(cmd_turn)" "$(say "$NO_CI_BODY
Beads walked: 0-13")")
run "Beads walked line but no Main CI first line" block "$T"

T=$(tx a5c "$(cmd_turn)" "$(say "Main CI: 88a4e60 red https://x/runs/2
$BACKLOG
$NO_CI_BODY")")
run "Main CI first line but no Beads walked line" block "$T"

T=$(tx a5d "$(cmd_turn)" "$(say "Main CI: unknown
$BACKLOG
$NO_CI_BODY
Beads walked: 0-13")")
run "Main CI line with no head sha" block "$T"

T=$(tx a5e "$(cmd_turn)" "$(say "$NO_CI_BODY
Main CI: 88a4e60 green https://x/runs/3
Beads walked: 0-13")")
run "Main CI line is not the first line" block "$T"

T=$(tx a5f "$(cmd_turn)" "$(say "**Main CI:** 88a4e60 red https://x/runs/2
**Backlog:** 66 open, 12 no milestone, 5 blocked, 2 claimed, not read

Short recap: nothing changed.
Beads walked: 0-13")")
run "short recap that keeps all three lines, with Markdown marks" pass "$T"

T=$(tx a5g "$(cmd_turn)" "$(say "Main CI: 88a4e60 green https://x/runs/4

## Waiting room
Nobody waits.
Beads walked: 0-13")")
run "no Backlog line" block "$T"

T=$(tx a5h "$(cmd_turn)" "$(say "Main CI: 88a4e60 green https://x/runs/4
Short recap: nothing changed.
$BACKLOG
Beads walked: 0-13")")
run "Backlog line is the third line, not the second" block "$T"

T=$(tx a5i "$(cmd_turn)" "$(say "Main CI: 88a4e60 green https://x/runs/4
Backlog: not read
Beads walked: 0-13")")
run "Backlog line that says not read" pass "$T"

T=$(tx a5k "$(cmd_turn)" "$(say "Main CI: 88a4e60 green https://x/runs/4
Backlog:
Beads walked: 0-13")")
run "Backlog line with nothing after the label" block "$T"

T=$(tx a5j "$(cmd_turn)" "$(say "Main CI: 88a4e60 green https://x/runs/4
$BACKLOG
Beads walked: 0-13")")
run "a report of three lines with the Backlog second" pass "$T"

DECIDE_HEAD='Main CI: 88a4e60 green https://x/runs/4
Backlog: 3 open, 0 no milestone, 0 blocked, 1 claimed, full read 2026-10-06T10:00Z

## Waiting on a human'

T=$(tx d1 "$(cmd_turn)" "$(say "$DECIDE_HEAD
- Issue 12 is waiting on a decision. See https://x/issues/12.
Beads walked: 0-13")")
run "waiting on a decision with only a link" block "$T"

T=$(tx d2 "$(cmd_turn)" "$(say "$DECIDE_HEAD
Issue 12 is waiting on a decision. Keep the old API or drop it?
- Keep: costs a shim, unblocks the release.
- Drop: costs a major version, unblocks the cleanup.
Recommend keep, because the release is due. https://x/issues/12
Beads walked: 0-13")")
run "waiting on a decision with two options under it" pass "$T"

T=$(tx d3 "$(cmd_turn)" "$(say "$DECIDE_HEAD
Issue 12 needs a decision.
- Keep the old API.
Beads walked: 0-13")")
run "needs a decision with one option only" block "$T"

T=$(tx d4 "$(cmd_turn)" "$(say "$DECIDE_HEAD
Issue 12 waits on the owner's choice.
Option A: keep it. Option B: drop it.
Beads walked: 0-13")")
run "options in one prose line do not count" block "$T"

T=$(tx d5 "$(cmd_turn)" "$(say "$DECIDE_HEAD
No pending decision. Nothing waits on a decision this round.
Beads walked: 0-13")")
run "a line that denies any pending decision" pass "$T"

T=$(tx d6 "$(cmd_turn)" "$(say "$DECIDE_HEAD
Issue 12 is waiting on a decision.

| Option | Cost | Unblocks |
|---|---|---|
| Keep | a shim | the release |
| Drop | a major version | the cleanup |
Beads walked: 0-13")")
run "options in a table" pass "$T"

WR_HEAD='Main CI: 88a4e60 green https://x/runs/4
Backlog: 3 open, 0 no milestone, 0 blocked, 1 claimed, full read 2026-10-06T10:00Z
'

T=$(tx w1 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
- #41 Fix the mailer. No overlap test run yet.

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "waiting-room entry says no overlap test run yet" block "$T"

T=$(tx w2 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
- #41 Fix the mailer.
- #42 Fix the lint. Blocked by PR #9.

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "waiting-room entry with no blocking PR, files, or bed" block "$T"

T=$(tx w3 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
- #42 Fix the lint. Blocked by PR #9.
- #43 Edit the round page. Shares hooks/triage-loop-stop.sh with #42.
- #44 Add a check. Waits for a bed.

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "each waiting-room entry names a PR, files, or a bed" pass "$T"

T=$(tx w4 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
| Patient | Blocking PR | Shared files |
|---|---|---|
| #42 Fix the lint | #9 | skills/triage-loop/ROUND.md |
| #45 Fix the docs | none | none |

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "waiting-room table row with none, none" block "$T"

T=$(tx w5 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
| Patient | Blocking PR | Shared files |
|---|---|---|
| #42 Fix the lint | PR #9 | skills/triage-loop/ROUND.md |

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "waiting-room table that names PR and files" pass "$T"

T=$(tx w6 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
- #46 Fix the hook
  - Blocked by PR #9.

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "indented line under an entry names the PR" pass "$T"

T=$(tx w7 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
- #46 [Fix the hook](https://git.grey.ooo/Grey.ooo/agent-standards/issues/46)

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "an issue link alone is not a file path" block "$T"

T=$(tx w8 "$(cmd_turn)" "$(say "$WR_HEAD
## Waiting room
Nobody waits. No overlap test run yet.

## Next round
Back in 30 minutes.
Beads walked: 0-13")")
run "the note no overlap test run yet in prose" block "$T"

T=$(tx a6 "$(cmd_turn)" "$(say "Quiet ward. Nothing to do.")")
run "a short report with no table and no line" block "$T"

T=$(tx a7 "$(cmd_turn)" "$(say "$REPORT_BODY")")
run "a repeat stop" pass "$T" '{"stop_hook_active":true}'

T=$(tx a8 "$(cmd_turn)" "$(say "$TABLE")")
run "a heartbeat turn that holds only a bed table" pass "$T"

T=$(tx a9 "$(cmd_turn)" "$(say "$TABLE

$REPORT_BODY")")
run "a bed table inside a round report, no line" block "$T"

T=$(tx a10 "$(cmd_turn "triage-loop")" "$(say "$REPORT_BODY")")
run "the command name with no leading slash" block "$T"

T=$(tx a11 "$(cmd_turn "/plugin:triage-loop")" "$(say "$REPORT_BODY")")
run "the command name with a plugin prefix" block "$T"

T=$(tx a12 "$(cmd_turn)" "$(say "$REPORT_BODY")")
run "last_assistant_message holds the line, the transcript lags" pass "$T" \
    "$(jq -cn --arg m "$REPORT_BODY
Beads walked: 0-13" '{last_assistant_message:$m}')"

T=$(tx a13 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: 0-13")")
run "last_assistant_message lacks the line, the transcript has it" block "$T" \
    "$(jq -cn --arg m "$REPORT_BODY" '{last_assistant_message:$m}')"

# --- Turns that pass untouched ----------------------------------------------------
T=$(tx b1 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: 0-13")" "$(chat_turn "Thanks. Now fix the typo in README.")" "$(say "Fixed it.")")
run "a plain chat turn after a triage-loop turn" pass "$T"

T=$(tx b2 "$(cmd_turn "/ward-status")" "$(say "Beds: 2")")
run "a turn that another skill started" pass "$T"

T=$(tx b3 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: 0-13")" "$(cmd_turn "/ward-status")" "$(skill_body)" "$(say "Beds: 2")")
run "another skill's turn, in a session that ran a triage loop earlier" pass "$T"

T=$(tx b4 "$(cmd_turn)" "$(say "$REPORT_BODY
Beads walked: 0-13")" "$(peer_turn)" "$(say "Recorded the heartbeat.")")
run "a worker heartbeat after a triage-loop turn" pass "$T"

T=$(tx b5 "$(chat_turn "What does the stop hook do?")" "$(say "It checks the bead walk.")")
run "a session that never ran the command" pass "$T"

T=$(tx b6 "$(chat_turn "Quote: <command-message>triage-loop</command-message> <command-name>/triage-loop</command-name>")" "$(say "Noted.")")
run "a chat message that quotes the tag" pass "$T"

T=$(tx b7 "$(cmd_turn)" "$(side_say "$REPORT_BODY")")
run "a subagent's sidechain message does not count" pass "$T"

T=$(tx b8 "$(cmd_turn)" "$(say "$REPORT_BODY")")
run "a subagent stop (agent_id in the input)" pass "$T" '{"agent_id":"a1","agent_type":"general-purpose"}'

: >"$TMP/empty"
run "an empty transcript" pass "$TMP/empty"
run "a missing transcript" pass "$TMP/nope"
printf 'not json\n{"half":\n' >"$TMP/garbage"
run "a garbage transcript" pass "$TMP/garbage"
T=$(tx b9 "not json" "$(cmd_turn)" "{broken" "$(say "$REPORT_BODY")")
run "bad lines around good ones are skipped" block "$T"

# --- A bead that asks the user for a stale claim, a held PR, or an idle PR ---------
ASK_BODY() {  # $1 = the bead line
    printf 'Main CI: 88a4e60 green https://x/runs/3\n%s\n\n## The beads\n- Bead 5: nothing\n%s\n- Bead 12: Waiting on a human, PR 9\n\n## Waiting on a human\nPR 9.\nBeads walked: 0-13' "$BACKLOG" "$1"
}
T=$(tx d1 "$(cmd_turn)" "$(say "$(ASK_BODY '- Bead 10: Waiting on the user, the claim on issue 2337 is stale')")")
run "bead 10 waits on the user" block "$T"
T=$(tx d2 "$(cmd_turn)" "$(say "$(ASK_BODY '- Bead 7b: waiting on a human, PR 2338 is idle')")")
run "bead 7b waits on a human" block "$T"
T=$(tx d3 "$(cmd_turn)" "$(say "$(ASK_BODY '- Bead 7: Acted, asked the user about PR 2335')")")
run "bead 7 asked the user" block "$T"
T=$(tx d4 "$(cmd_turn)" "$(say "$(ASK_BODY '- Bead 10: Acted, released the stale claim on issue 2337, admitted a worker')")")
run "bead 10 names its action" pass "$T"
T=$(tx d5 "$(cmd_turn)" "$(say "$(ASK_BODY '- Bead 7b: Waiting on the CI run of PR 2335')")")
run "bead 7b names the event it waits on" pass "$T"

# --- A loop turn with no timer: arm the loop before a side task (issue 349) --------
FULL="$REPORT_BODY
Beads walked: 0-13"
T=$(tx t1 "$(NOTIMER=1 cmd_turn)" "$(say "$FULL")")
run "a complete round report and no timer call" block "$T"
T=$(tx t2 "$(NOTIMER=1 cmd_turn)" "$(timer_use ScheduleWakeup)" "$(say "$FULL")")
run "ScheduleWakeup arms the timer" pass "$T"
T=$(tx t3 "$(NOTIMER=1 cmd_turn)" "$(timer_use CronCreate)" "$(say "$FULL")")
run "CronCreate arms the timer" pass "$T"
T=$(tx t4 "$(NOTIMER=1 cmd_turn /triage-loop "2 once")" "$(say "$FULL")")
run "once mode needs no timer" pass "$T"
T=$(tx t5 "$(NOTIMER=1 cmd_turn)" "$(say "$TABLE")")
run "a heartbeat turn needs no timer" pass "$T"
T=$(tx t6 "$(cmd_turn)" "$(say "$FULL")" "$(chat_turn "Side task: fix the typo.")" "$(say "Fixed.")")
run "a side-task chat turn is not the hook's business" pass "$T"
T=$(tx t7 "$(NOTIMER=1 cmd_turn)" "$(say "$FULL")" "$(timer_use)" )
run "a timer call after the report still counts" pass "$T"

# runp <name> <expect> <transcript>: a /pr-patrol turn. The reason names pr-patrol, not beads.
patrol_turn() {  # $1 = args
    tpos=$((tpos + 1))
    jq -cn --arg c "<command-message>pr-patrol</command-message>
<command-name>/pr-patrol</command-name>
<command-args>${1:-}</command-args>" --argjson t "$tpos" \
        '{type:"user",isSidechain:false,message:{role:"user",content:$c},turnPosition:{promptIndex:$t,turnIndex:$t}}'
}
runp() {
    local name=$1 expect=$2 tr=$3 input out got
    n=$((n + 1))
    input=$(jq -cn --arg p "$tr" '{session_id:"s",transcript_path:$p,stop_hook_active:false,hook_event_name:"Stop"}')
    out=$(printf '%s' "$input" | "$BASH_BIN" "$HOOK" 2>/dev/null)
    got=pass
    if [ -n "$out" ]; then
        printf '%s' "$out" | jq -e '.decision == "block" and (.reason | test("pr-patrol"))' >/dev/null 2>&1 && got=block || got="bad-output:$out"
    fi
    if [ "$got" = "$expect" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %2d  %s: expected %s, got %s\n' "$n" "$name" "$expect" "$got"; fi
}
T=$(tx p1 "$(patrol_turn)" "$(say "Pass 1: nothing sick.")")
runp "a patrol turn with no timer call" block "$T"
T=$(tx p2 "$(patrol_turn)" "$(timer_use ScheduleWakeup)" "$(say "Pass 1: nothing sick.")")
runp "a patrol turn that calls ScheduleWakeup" pass "$T"
T=$(tx p3 "$(patrol_turn once)" "$(say "Pass 1: nothing sick.")")
runp "a patrol turn in once mode" pass "$T"
T=$(tx p4 "$(patrol_turn)" "$(skill_body)" "$(say "x")")
runp "a patrol turn with no timer, after the skill body" block "$T"
T=$(tx p5 "$(patrol_turn)" "$(say "x")")
n=$((n + 1))
if [ -z "$(jq -cn --arg p "$T" '{session_id:"s",transcript_path:$p,stop_hook_active:true}' | "$BASH_BIN" "$HOOK" 2>/dev/null)" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %2d  a repeat stop on a patrol turn\n' "$n"; fi

# --- Fail-open rows that bypass run() ------------------------------------------
expect_pass() {  # $1 = name, rest = command
    local name=$1 out rc
    shift
    n=$((n + 1))
    out=$("$@" 2>/dev/null); rc=$?
    if [ -z "$out" ] && [ "$rc" -eq 0 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %2d  %s: got %s (exit %s)\n' "$n" "$name" "$out" "$rc"; fi
}
T=$(tx c1 "$(cmd_turn)" "$(say "$REPORT_BODY")")
EVENT=$(jq -cn --arg p "$T" '{session_id:"s",transcript_path:$p,stop_hook_active:false}')
NOJQ="$TMP/nojq"
mkdir -p "$NOJQ"
expect_pass "jq missing" env PATH="$NOJQ" "$BASH_BIN" -c 'printf "%s" "$1" | "$2" "$3"' _ "$EVENT" "$BASH_BIN" "$HOOK"
expect_pass "empty stdin" "$BASH_BIN" -c ': | "$1" "$2"' _ "$BASH_BIN" "$HOOK"
expect_pass "stdin that is not JSON" "$BASH_BIN" -c 'printf "garbage" | "$1" "$2"' _ "$BASH_BIN" "$HOOK"
chmod 000 "$T"
if [ -r "$T" ]; then
    : # running as root: the file stays readable, so skip the unreadable row
else
    expect_pass "an unreadable transcript" "$BASH_BIN" -c 'printf "%s" "$1" | "$2" "$3"' _ "$EVENT" "$BASH_BIN" "$HOOK"
fi
chmod 600 "$T"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
