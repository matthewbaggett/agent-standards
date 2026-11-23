#!/usr/bin/env bash
# Stop hook. A session sometimes ends its turn after it names more checkable work: "not measured",
# "a follow-up", "needs a test". A test could prove each item, and the session does not do it. This
# hook reads the last assistant message, finds each line that names such work, and holds the stop
# once so the session does the work. See issue 312.
#
# Canonical copy: agent-standards/hooks/check-named-work.sh. A consuming project symlinks it into
# .claude/hooks/ and registers it as a Stop hook next to check-green-claims.sh.
#
# Rules:
#   - A line that names work left undone is a hit. Phrases: "not checked", "not measured",
#     "not tested", "not verified", "not run", "untested", "unmeasured", "a follow-up",
#     "needs a test", "still to test", "waits on".
#   - A line that also holds a decision phrase is no hit. Phrases: "needs a decision", "your call",
#     "your decision", "up to you", "you decide", "you choose". The user owns that item.
#   - A line that denies the gap ("no follow-up", "nothing left") is no hit.
#   - Every named item is in scope. The hook does not tell work in the user's task from work
#     outside it.
#   - The hook blocks one time for each turn. The stop that follows a block has stop_hook_active
#     set. The hook lets that stop pass and prints one line that says so. It cannot loop.
#
# The block message tells the session to do the work or say why it cannot, and to keep each active
# task and each dangling task on its task list. A dangling task is work that the session named and
# left open.
#
# The hook fails open on every fault: no jq, bad stdin, or no message. A subagent stop passes.
#
# Test table: hooks/check-named-work.test.sh.
#
# stdin:  {"session_id":"...","transcript_path":"...","stop_hook_active":bool,
#          "last_assistant_message":"..."}
# stdout: {"decision":"block","reason":"..."} to hold the stop once,
#         {"systemMessage":"..."} on the second stop, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
[ -n "$INPUT" ] || exit 0
# A coordinator session sets AGENT_STANDARDS_COORDINATOR=1. Its Stop turns cost a full context each, so
# the hook lets it stop. See issue 552.
[ "${AGENT_STANDARDS_COORDINATOR:-0}" != 1 ] || exit 0

ACTIVE=$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null) || exit 0
[ -z "$(printf '%s' "$INPUT" | jq -r '.agent_id // empty' 2>/dev/null)" ] || exit 0

TEXT=$(printf '%s' "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)
if [ -z "$TEXT" ]; then
    TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
    if [ -n "$TRANSCRIPT" ] && [ -r "$TRANSCRIPT" ]; then
        # shellcheck disable=SC2016  # the $ names are jq variables
        TEXT=$(jq -nR '[inputs | fromjson? | select(.type == "assistant" and .isSidechain != true)
            | .message.content | if type == "string" then . else (map(select(.type == "text") | .text) | join("\n")) end
            | select(length > 0)] | last // ""' -r "$TRANSCRIPT" 2>/dev/null)
    fi
fi
[ -n "$TEXT" ] || exit 0

NAMED='not (yet )?(checked|measured|tested|verified|run|confirmed)|un(tested|measured|verified|checked)|follow-?[- ]?ups?|needs? (a |more )?(test|tests|check|measurement)|still (to|needs to) (test|check|measure|verify)|waits? on'
DECISION='needs? (a |your )?decision|your (call|decision)|up to you|you (decide|choose)'
DENIAL='(no|nothing|none|zero|without)( other| more| further| left| open)* (follow-?[- ]?ups?|work|items?|gaps?)'

HITS=()
fence=no
while IFS= read -r line; do
    case "$line" in '```'*) if [ "$fence" = no ]; then fence=yes; else fence=no; fi; continue ;; esac
    [ "$fence" = no ] || continue
    [ -n "$line" ] || continue
    lower=$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]')
    printf '%s' "$lower" | grep -Eq "$NAMED" || continue
    printf '%s' "$lower" | grep -Eq "$DECISION" && continue
    printf '%s' "$lower" | grep -Eq "$DENIAL" && continue
    HITS+=("$(printf '%s' "$line" | cut -c1-160)")
done <<<"$TEXT"

[ "${#HITS[@]}" -gt 0 ] || exit 0

if [ "$ACTIVE" != "false" ]; then
    jq -cn --argjson n "${#HITS[@]}" \
        '{systemMessage: ("check-named-work: the report still names " + ($n | tostring) + " open item(s). The hook blocks one time for each turn, so this stop passes.")}' 2>/dev/null
    exit 0
fi

LIST=""
for h in "${HITS[@]}"; do LIST="$LIST
- $h"; done
REASON="The report names work that a test can prove, and the work is not done. Do each item now, or say why you cannot. An item that needs a decision from the user is the one exception.${LIST}

Also put each active task and each dangling task on your task list. A dangling task is work that you named and left open."
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
