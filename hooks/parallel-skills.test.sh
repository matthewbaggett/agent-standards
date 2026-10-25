#!/usr/bin/env bash
# Test for parallel-skills.sh. Each row runs the hook in a scratch project and checks whether
# it printed the start note ("note") or stayed silent ("silent").
# Run it from anywhere:  hooks/parallel-skills.test.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/parallel-skills.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0
check() {  # $1 = name, $2 = want, $3 = got
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (want $2, got $3)"; fi
}
run() {  # $1 = project dir, $2 = hook input JSON. Prints "note" or "silent".
    local out
    out=$(CLAUDE_PROJECT_DIR="$1" XDG_STATE_HOME="$TMP/state" bash "$HOOK" <<<"$2")
    case "$out" in *"PARALLEL SKILLS"*) echo note ;; "") echo silent ;; *) echo other ;; esac
}

proj="$TMP/proj"
mkdir -p "$proj/.claude"
START='{"source":"startup"}'

def=$(CLAUDE_PROJECT_DIR="$proj" XDG_STATE_HOME="$TMP/state0" bash "$HOOK" <<<"$START")
case "$def" in *"/triage-loop interactive"*"/pr-patrol"*) check "no conf gives the default list" ok ok ;; *) check "no conf gives the default list" ok bad ;; esac

printf '# only a comment\n\n' >"$proj/.claude/parallel-skills.conf"
check "an empty conf is the opt-out" silent "$(run "$proj" "$START")"

printf 'triage-loop interactive  # the nurse\npr-patrol\n' >"$proj/.claude/parallel-skills.conf"
first=$(CLAUDE_PROJECT_DIR="$proj" XDG_STATE_HOME="$TMP/state" bash "$HOOK" <<<"$START")
case "$first" in *"/triage-loop interactive"*"/pr-patrol"*) check "the note names both skills" ok ok ;; *) check "the note names both skills" ok bad ;; esac
case "$first" in *"# the nurse"*) check "a comment is stripped" ok bad ;; *) check "a comment is stripped" ok ok ;; esac

check "a second start the same day is silent" silent "$(run "$proj" "$START")"
check "a resume is silent" silent "$(run "$proj" '{"source":"resume"}')"
check "FORCE ignores the stamp" note "$(PARALLEL_SKILLS_FORCE=1 run "$proj" "$START")"
check "a worktree shares the stamp" silent "$(run "$proj/.claude/worktrees/x" "$START")"

# A new day clears the stamp.
find "$TMP/state" -name '*.day' -exec sh -c 'echo 2000-01-01 >"$1"' _ {} \;
check "a new day starts again" note "$(run "$proj" "$START")"

echo "parallel-skills.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
