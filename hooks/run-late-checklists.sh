#!/usr/bin/env bash
# SessionStart hook. Starts each overdue checklist in a background session.
#
# A checklist has a cadence: hourly, daily, weekly, or monthly. The project state file holds
# the time each cadence last finished (checklist.<cadence>.last_run). This hook compares that
# time with the limit of the cadence. For each overdue cadence it takes the lock of the cadence
# and starts `claude -p "/<cadence>-qc"` in the background. It never waits for the run, and it
# never blocks the start of the user's session. See docs/Topics/Checklists.md.
#
# | Cadence | Limit    | Skill        |
# |---------|----------|--------------|
# | hourly  | 1 hour   | hourly-qc    |
# | daily   | 1 day    | daily-qc     |
# | weekly  | 7 days   | weekly-qc    |
# | monthly | 30 days  | monthly-qc   |
#
# It starts nothing when:
#   1. This session is itself a checklist run (AGENT_STANDARDS_CHECKLIST_RUN is set).
#   2. The session did not start fresh. The hook input names a source other than "startup".
#   3. A triage-loop or pr-patrol session runs on this machine. The loops file their own work.
#   4. The cadence holds a live lock. A run of that cadence is already going.
#   5. The last run of the cadence failed less than 15 minutes ago. A failed run does not reset
#      the clock, so without this gap each new session would start the failed run again.
#   6. The weekly cadence only: the workroot is off the default branch or has local changes.
#      weekly-qc switches the checkout to the default branch.
#
# A run ends in one of two ways. The skill calls `project-state.sh checklist-finish` with ok or
# findings. Or the skill never gets there, and this script records failed when the session
# exits. Either way the lock goes away. A crashed run leaves a lock that expires after 2 hours.
#
# Modes:  run-late-checklists.sh              the SessionStart hook. Reads the hook JSON on stdin
#         run-late-checklists.sh --run <c>    the background runner. The hook starts it
# stdout: one line for each checklist it started. A SessionStart hook puts stdout in the session.
#         One line when it skipped an overdue checklist for a reason that the user can fix.
# env:    AGENT_STANDARDS_CHECKLIST_RUN      set inside a run. Stops a run from starting runs
#         CHECKLIST_CMD                      the session command. Default: claude
#         CHECKLIST_ARGS                     extra arguments for it, one string. Default: none
#         CHECKLIST_LIMIT_<NAME>             seconds. NAME is HOURLY, DAILY, WEEKLY, or MONTHLY
#         CHECKLIST_LOCK_SECS                lock lifetime. Default: 7200
#         CHECKLIST_RETRY_SECS               gap after a failed run. Default: 900
#         CHECKLIST_NOW                      epoch seconds that replace the clock. For the test
#         CHECKLIST_LOOP_PATTERN             egrep for the command line of a loop session.
#                                            Default: (triage-loop|pr-patrol)
#         CHECKLIST_OFF                      set to 1 to turn the hook off
#
# Never fatal. Every path of the hook mode exits 0.
set -uo pipefail

# The installer may link this script into .claude/hooks/. Follow the link to find the helpers.
SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
SELF="$HERE/$(basename -- "$SRC")"
STATE_SH="$HERE/../bin/project-state.sh"
[ -x "$STATE_SH" ] || STATE_SH="$HERE/project-state.sh"

CADENCES=(hourly daily weekly monthly)
LOCK_SECS=${CHECKLIST_LOCK_SECS:-7200}
RETRY_SECS=${CHECKLIST_RETRY_SECS:-900}
CMD=${CHECKLIST_CMD:-claude}

now_epoch() { printf '%s' "${CHECKLIST_NOW:-$(date -u +%s)}"; }

# Seconds since the epoch for a UTC time such as 2026-10-24T09:00:00Z. Prints nothing on a bad value.
to_epoch() {
    date -u -d "$1" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null
}

state() { "$STATE_SH" "$@"; }

limit_of() {
    local name var
    name=$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
    var="CHECKLIST_LIMIT_$name"
    if [ -n "${!var:-}" ]; then printf '%s' "${!var}"; return; fi
    case $1 in
        hourly)  printf 3600 ;;
        daily)   printf 86400 ;;
        weekly)  printf 604800 ;;
        monthly) printf 2592000 ;;
    esac
}

# --- The background runner ---------------------------------------------------------------

if [ "${1:-}" = "--run" ]; then
    c=${2:-}
    case $c in hourly | daily | weekly | monthly) ;; *) echo "run-late-checklists: bad cadence '$c'" >&2; exit 2 ;; esac
    export AGENT_STANDARDS_CHECKLIST_RUN=$c
    root=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}" && git rev-parse --show-toplevel 2>/dev/null) || root=${CLAUDE_PROJECT_DIR:-$PWD}
    # The main checkout holds the state file. Start there, even from a worktree.
    common=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
    [ -z "$common" ] || [ ! -d "${common%/.git}" ] || root=${common%/.git}
    log_dir="${common:-$root/.git}/agent-standards"
    mkdir -p "$log_dir" 2>/dev/null || true
    log="$log_dir/checklist-$c.log"
    # `claude -p "/<c>-qc"` finds the skill through .claude/skills/ of its start directory. A link
    # that dangles there makes it print "Unknown command". The main checkout is not the checkout
    # where the hook ran, and its submodule may be empty. So find a start directory where the
    # skill resolves: the main checkout first, after a wiring repair, then the hook's own checkout.
    skill_ok() { [ -r "$1/.claude/skills/$c-qc/SKILL.md" ]; }
    hookroot=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}" && git rev-parse --show-toplevel 2>/dev/null) || hookroot=$root
    start=""
    if skill_ok "$root"; then
        start=$root
    else
        if [ -x "$root/.claude/check-wiring.sh" ]; then
            ( cd "$root" && CLAUDE_PROJECT_DIR=$root "$root/.claude/check-wiring.sh" ) >/dev/null 2>&1 || true
        fi
        if skill_ok "$root"; then start=$root
        elif skill_ok "$hookroot"; then start=$hookroot
        fi
    fi
    if [ -z "$start" ]; then
        {
            echo "run-late-checklists: the /$c-qc skill is not found."
            echo ".claude/skills/$c-qc/SKILL.md does not resolve in $root, nor in $hookroot."
            echo "The .claude/agent-standards submodule is probably empty there. Run: git submodule update --init"
        } >"$log"
        state checklist-finish "$c" failed 2>/dev/null || true
        echo "run-late-checklists: the /$c-qc skill is not found. Recorded failed. Log: $log" >&2
        exit 0
    fi
    cd "$start" || exit 1
    # shellcheck disable=SC2086  # CHECKLIST_ARGS is a list of words on purpose
    "$CMD" ${CHECKLIST_ARGS:-} -p "/$c-qc" >"$log" 2>&1
    rc=$?
    # The skill clears the lock when it finishes. A lock that is still there means it did not.
    if state get "checklist.$c.lock_until" >/dev/null 2>&1; then
        state checklist-finish "$c" failed 2>/dev/null || true
        echo "run-late-checklists: the $c run ended with exit $rc and no result. Recorded failed. Log: $log" >&2
    fi
    exit 0
fi

# --- The SessionStart hook ----------------------------------------------------------------

say() { printf 'run-late-checklists: %s\n' "$*"; }

[ -z "${AGENT_STANDARDS_CHECKLIST_RUN:-}" ] || exit 0
[ "${CHECKLIST_OFF:-0}" != 1 ] || exit 0
if [ ! -x "$STATE_SH" ]; then
    say "the state helper project-state.sh is missing, so no checklist was checked or started. Run: git submodule update --init"
    exit 0
fi

INPUT=$(cat 2>/dev/null || true)
if [ -n "$INPUT" ] && command -v jq >/dev/null 2>&1; then
    source_kind=$(printf '%s' "$INPUT" | jq -r '.source // empty' 2>/dev/null || true)
    [ -z "$source_kind" ] || [ "$source_kind" = startup ] || exit 0
fi

# Read the overdue list first, so a fresh project costs one state read and no more.
now=$(now_epoch)
overdue=()
for c in "${CADENCES[@]}"; do
    last=$(state get "checklist.$c.last_run" 2>/dev/null || true)
    limit=$(limit_of "$c")
    if [ -n "$last" ]; then
        t=$(to_epoch "$last" || true)
        if [ -n "$t" ] && [ $((now - t)) -lt "$limit" ]; then continue; fi
    fi
    # A failed run does not reset the clock. Wait before the next try.
    if [ "$(state get "checklist.$c.last_result" 2>/dev/null || true)" = failed ]; then
        fin=$(state get "checklist.$c.last_finished" 2>/dev/null || true)
        t=$(to_epoch "$fin" || true)
        if [ -n "$t" ] && [ $((now - t)) -lt "$RETRY_SECS" ]; then continue; fi
    fi
    overdue+=("$c")
done
[ "${#overdue[@]}" -gt 0 ] || exit 0

# A loop session files its own work. Do not stack a checklist on top of it.
pattern=${CHECKLIST_LOOP_PATTERN:-(triage-loop|pr-patrol)}
if pgrep -f -- "claude.*($pattern)" >/dev/null 2>&1; then
    say "a triage-loop or pr-patrol session runs here. Skipped the overdue checklists: ${overdue[*]}."
    exit 0
fi

command -v "$CMD" >/dev/null 2>&1 || { say "'$CMD' is not on PATH. Skipped the overdue checklists: ${overdue[*]}."; exit 0; }

for c in "${overdue[@]}"; do
    if [ "$c" = weekly ]; then
        root=$(cd "${CLAUDE_PROJECT_DIR:-$PWD}" && git rev-parse --show-toplevel 2>/dev/null || true)
        if [ -n "$root" ]; then
            br=$(git -C "$root" branch --show-current 2>/dev/null || true)
            def=$(git -C "$root" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
            def=${def#origin/}
            dirty=$(git -C "$root" status --porcelain --untracked-files=no 2>/dev/null || true)
            if [ "$br" != "${def:-main}" ] || [ -n "$dirty" ]; then
                say "the weekly checklist is overdue. Skipped it, because this checkout is off ${def:-main} or has local changes."
                continue
            fi
        fi
    fi
    state claim "checklist.$c.lock_until" "$LOCK_SECS" 2>/dev/null || continue
    last=$(state get "checklist.$c.last_run" 2>/dev/null || true)
    ( nohup "$SELF" --run "$c" >/dev/null 2>&1 </dev/null & ) >/dev/null 2>&1
    say "started the $c checklist in the background (last run ${last:-never})."
done
exit 0
