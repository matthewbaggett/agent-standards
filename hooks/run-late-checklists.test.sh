#!/usr/bin/env bash
# Test for run-late-checklists.sh. Each case builds a state file, runs the hook with a stub in
# place of `claude`, and checks which checklists started and what the state file holds after.
# Run it from anywhere:  hooks/run-late-checklists.test.sh
# Needs git. It exits 2 without git.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

command -v git >/dev/null 2>&1 || { echo "run-late-checklists.test: git is not installed" >&2; exit 2; }
unset CLAUDE_PROJECT_DIR AGENT_STANDARDS_STATE_FILE AGENT_STANDARDS_STATE_NAME AGENT_STANDARDS_CHECKLIST_RUN
unset CHECKLIST_OFF CHECKLIST_LIMIT_HOURLY CHECKLIST_LIMIT_DAILY CHECKLIST_LIMIT_WEEKLY CHECKLIST_LIMIT_MONTHLY

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
HOOK=$REPO/hooks/run-late-checklists.sh
PS=$REPO/bin/project-state.sh
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# A project with one commit on main, and a stub for the session command.
git init -q -b main "$TMP/proj"
git -C "$TMP/proj" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m one
export CLAUDE_PROJECT_DIR=$TMP/proj
export AGENT_STANDARDS_STATE_FILE=$TMP/proj/.agent-standards-state.yml
CALLS=$TMP/calls.log
cat >"$TMP/stub.sh" <<EOF
#!/usr/bin/env bash
# The stub session. It logs the skill name. STUB_MODE picks the ending.
printf '%s\n' "\${AGENT_STANDARDS_CHECKLIST_RUN:-none} \$*" >>"$CALLS"
sleep "\${STUB_SLEEP:-0}"
c=\${AGENT_STANDARDS_CHECKLIST_RUN:-none}
case "\${STUB_MODE:-ok}" in
    ok)       "$PS" checklist-finish "\$c" ok ;;
    findings) "$PS" checklist-finish "\$c" findings ;;
    fail)     exit 1 ;;
esac
EOF
chmod +x "$TMP/stub.sh"
export CHECKLIST_CMD=$TMP/stub.sh
# Match nothing, so the host's own sessions never count as a loop.
export CHECKLIST_LOOP_PATTERN='no-such-loop-345'

reset() { rm -f "$AGENT_STANDARDS_STATE_FILE" "$CALLS"; rm -rf "$AGENT_STANDARDS_STATE_FILE.lock"; unset STUB_MODE STUB_SLEEP; }
hook() { bash "$HOOK" <<<"${1:-{\}}"; }
# Wait until no cadence holds a lock, up to 10 seconds.
settle() {
    local i c held
    for (( i = 0; i < 100; i++ )); do
        held=0
        for c in hourly daily weekly monthly; do "$PS" get "checklist.$c.lock_until" >/dev/null 2>&1 && held=1; done
        [ "$held" -eq 0 ] && return 0
        sleep 0.1
    done
    return 1
}
started() { [ -f "$CALLS" ] && awk '{ print $1 }' "$CALLS" | sort | tr '\n' ' ' | sed 's/ $//'; }

# --- a project with no state starts every cadence ----------------------------------------------
reset
out=$(hook); rc=$?
expect "fresh: the hook exits 0" "$rc"
settle; expect "fresh: every run ends" $?
[ "$(started)" = "daily hourly monthly weekly" ]; expect "fresh: all four cadences start" $?
grep -q '^hourly -p /hourly-qc$' "$CALLS" && grep -q '^monthly -p /monthly-qc$' "$CALLS"; expect "fresh: each run gets its own skill" $?
[ "$(printf '%s\n' "$out" | grep -c 'started the')" = 4 ]; expect "fresh: one line for each start" $?
for c in hourly daily weekly monthly; do "$PS" get "checklist.$c.last_run" >/dev/null; expect "fresh: $c.last_run written by the run" $?; done
[ "$("$PS" get checklist.daily.last_result)" = ok ]; expect "fresh: the result is written" $?

# --- a second start finds nothing overdue ------------------------------------------------------
rm -f "$CALLS"
out=$(hook)
sleep 0.3
[ -z "$out" ] && [ ! -f "$CALLS" ]; expect "repeat: nothing starts, nothing prints" $?

# --- only the overdue cadence starts -------------------------------------------------------------
rm -f "$CALLS"
"$PS" set checklist.daily.last_run 2020-01-01T00:00:00Z
hook >/dev/null; settle
[ "$(started)" = daily ]; expect "overdue: only daily starts" $?
rm -f "$CALLS"
"$PS" set checklist.monthly.last_run "$("$PS" get checklist.monthly.last_run)"
CHECKLIST_LIMIT_WEEKLY=0 hook >/dev/null; settle
[ "$(started)" = "hourly weekly" ] || [ "$(started)" = weekly ]; expect "limit: CHECKLIST_LIMIT_WEEKLY=0 makes weekly overdue" $?

# --- the limit is the boundary ---------------------------------------------------------------------
reset
for c in hourly daily weekly monthly; do "$PS" set "checklist.$c.last_run" "$(date -u -v-30M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '30 minutes ago' +%Y-%m-%dT%H:%M:%SZ)"; done
hook >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "limit: 30 minutes old is not overdue for any cadence" $?
rm -f "$CALLS"
two_hours=$(date -u -v-2H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '2 hours ago' +%Y-%m-%dT%H:%M:%SZ)
"$PS" set checklist.hourly.last_run "$two_hours"
hook >/dev/null; settle
[ "$(started)" = hourly ]; expect "limit: 2 hours old is overdue for hourly only" $?
reset
eight_days=$(date -u -v-8d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '8 days ago' +%Y-%m-%dT%H:%M:%SZ)
fresh=$(date -u +%Y-%m-%dT%H:%M:%SZ)
for c in hourly daily monthly; do "$PS" set "checklist.$c.last_run" "$fresh"; done
"$PS" set checklist.weekly.last_run "$eight_days"
hook >/dev/null; settle
[ "$(started)" = weekly ]; expect "limit: 8 days old is overdue for weekly" $?

# --- a failed run does not reset the clock -------------------------------------------------------------
reset
for c in daily weekly monthly; do "$PS" set "checklist.$c.last_run" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; done
export STUB_MODE=fail
hook >/dev/null; settle; expect "fail: the failed run ends" $?
[ "$(started)" = hourly ]; expect "fail: hourly started" $?
[ "$("$PS" get checklist.hourly.last_result)" = failed ]; expect "fail: the runner records failed" $?
"$PS" get checklist.hourly.last_run >/dev/null 2>&1; [ $? -eq 1 ]; expect "fail: last_run stays unset" $?
"$PS" get checklist.hourly.last_finished >/dev/null; expect "fail: last_finished is written" $?
rm -f "$CALLS"
hook >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "fail: no retry inside the retry gap" $?
CHECKLIST_RETRY_SECS=0 hook >/dev/null; settle
[ "$(started)" = hourly ]; expect "fail: a retry after the gap" $?
unset STUB_MODE

# --- findings count as finished ---------------------------------------------------------------------------
reset
export STUB_MODE=findings
hook >/dev/null; settle
[ "$("$PS" get checklist.daily.last_result)" = findings ] && "$PS" get checklist.daily.last_run >/dev/null; expect "findings: the clock resets" $?
unset STUB_MODE

# --- the lock stops a second run --------------------------------------------------------------------------------
reset
"$PS" claim checklist.hourly.lock_until 600
for c in daily weekly monthly; do "$PS" set "checklist.$c.last_run" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; done
hook >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "lock: a held lock stops the run" $?
"$PS" set checklist.hourly.lock_until 2020-01-01T00:00:00Z
hook >/dev/null; settle
[ "$(started)" = hourly ]; expect "lock: an expired lock does not stop the run" $?

# --- the start never waits for the run -----------------------------------------------------------------------------
reset
export STUB_SLEEP=3
begin=$(date +%s)
hook >/dev/null
end=$(date +%s)
[ $((end - begin)) -lt 3 ]; expect "async: the hook returns before the run ends" $?
unset STUB_SLEEP
settle

# --- skip rules ------------------------------------------------------------------------------------------------------------
reset
AGENT_STANDARDS_CHECKLIST_RUN=daily hook >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "skip: a checklist run starts no run" $?
hook '{"source":"resume"}' >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "skip: a resumed session starts no run" $?
CHECKLIST_OFF=1 hook >/dev/null; sleep 0.3
[ ! -f "$CALLS" ]; expect "skip: CHECKLIST_OFF=1 turns it off" $?
hook '{"source":"startup"}' >/dev/null; settle
[ "$(started)" = "daily hourly monthly weekly" ]; expect "skip: a fresh session starts the runs" $?

if command -v pgrep >/dev/null 2>&1; then
    reset
    bash -c 'exec -a "claude /triage-loop-345-marker" sleep 20' &
    loop_pid=$!
    sleep 0.3
    out=$(CHECKLIST_LOOP_PATTERN='triage-loop-345-marker' hook)
    sleep 0.3
    kill "$loop_pid" 2>/dev/null; wait "$loop_pid" 2>/dev/null
    [ ! -f "$CALLS" ] && printf '%s' "$out" | grep -q 'triage-loop or pr-patrol'; expect "skip: a running loop session stops the runs, and the hook says so" $?
else
    echo "skip: pgrep is not installed, so the loop-session case did not run"
fi

reset
out=$(CHECKLIST_CMD=no-such-command-345 hook); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'not on PATH'; expect "skip: a missing session command is a note, not a failure" $?

reset
echo dirty >"$TMP/proj/tracked.txt"
git -C "$TMP/proj" add tracked.txt
echo more >>"$TMP/proj/tracked.txt"
out=$(hook); settle
[ "$(started)" = "daily hourly monthly" ] && printf '%s' "$out" | grep -q 'Skipped it'; expect "skip: a dirty checkout skips weekly only" $?
git -C "$TMP/proj" reset -q
rm -f "$TMP/proj/tracked.txt"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
