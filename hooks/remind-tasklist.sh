#!/usr/bin/env bash
# PostToolUse hook for every tool. Reminds the agent to update its task list. See
# docs/Topics/TaskList.md. Wired up via hooks/tasklist-hooks.settings.json.
#
# It counts the tool calls since the last call that changed the list (TodoWrite, TaskCreate,
# TaskUpdate, or the desktop app's update_plan). At the limit it adds one reminder to the agent's context, then counts again from
# zero. It never blocks a tool call: it always exits 0, and a fault in the hook stays silent.
#
# The limit is 12 calls. Set TASKLIST_REMIND_AFTER in the settings `env` block to change it.
# The count lives in one small file for each session, in TASKLIST_REMIND_DIR (default: the
# temporary directory). The hook runs a few milliseconds for each tool call, so it keeps no
# list state of its own and reads nothing else.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

event=$(cat) || exit 0
tool=$(jq -r '.tool_name // empty' <<<"$event" 2>/dev/null) || exit 0
session=$(jq -r '.session_id // empty' <<<"$event" 2>/dev/null) || exit 0
[ -n "$tool" ] && [ -n "$session" ] || exit 0

limit=${TASKLIST_REMIND_AFTER:-12}
case $limit in '' | *[!0-9]* | 0) limit=12 ;; esac

dir=${TASKLIST_REMIND_DIR:-${TMPDIR:-/tmp}}
file="$dir/agent-standards-tasklist-$(printf '%s' "$session" | tr -c 'A-Za-z0-9_-' '_')"

case $tool in
    TodoWrite | TaskCreate | TaskUpdate | mcp__ccd_turn__update_plan)
        echo 0 >"$file" 2>/dev/null
        exit 0 ;;
    TaskList | TaskGet)
        # A read of the list doesn't change it.
        ;;
esac

count=$(cat "$file" 2>/dev/null || echo 0)
case $count in '' | *[!0-9]*) count=0 ;; esac
count=$((count + 1))

if [ "$count" -lt "$limit" ]; then
    echo "$count" >"$file" 2>/dev/null
    exit 0
fi

echo 0 >"$file" 2>/dev/null
jq -cn --argjson n "$count" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: ("Task list check: " + ($n | tostring) + " tool calls have passed since the task list last changed. Update it now. Move a finished step to complete. Add a step you found. Drop a step you no longer need. Keep one step in progress. If the work has no list yet, open one.")}}'
exit 0
