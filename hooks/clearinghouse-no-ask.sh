#!/usr/bin/env bash
# PreToolUse hook. A clearinghouse must not stop and ask a question, because its whole room waits
# with it. This hook refuses each tool call that puts a question to the user from a clearinghouse
# session. The session queues the question for the questions keeper or the metatron instead. See
# "A clearinghouse never stops to ask" in CLAUDE.md.
#
# Canonical copy: agent-standards/hooks/clearinghouse-no-ask.sh. A consuming project symlinks it
# into .claude/hooks/ and registers it as a PreToolUse hook.
#
# A clearinghouse is a session whose latest title ends `: clearinghouse`. /dev-session sets that
# title in its first step, and the transcript records each title. A subagent gets the transcript
# of its parent, so the hook refuses a subagent of a clearinghouse too.
#
# Refused:
#   AskUserQuestion, ExitPlanMode               both wait for the user
#   start_session with initiation "offer"       the call waits for the user's choice
#   wrap_up with ask, actions, or blocked=true  the next-step box puts a question to the user
#
# The hook calls no model. It fails open on every fault.
#
# Test table: hooks/clearinghouse-no-ask.test.sh.
#
# stdin:  {"transcript_path":"...","tool_name":"...","tool_input":{...}}
# stdout: a PreToolUse deny decision, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
[ -n "$INPUT" ] || exit 0

ASKS=$(printf '%s' "$INPUT" | jq -r '
    (.tool_name // "") as $t
    | (.tool_input // {}) as $in
    | if ($t == "AskUserQuestion" or $t == "ExitPlanMode") then "yes"
      elif ($t | endswith("__start_session")) then (if $in.initiation == "offer" then "yes" else "no" end)
      elif ($t | endswith("__wrap_up")) then
        (if ($in.ask // "") != "" or (($in.actions // []) | length) > 0 or $in.blocked == true then "yes" else "no" end)
      else "no" end' 2>/dev/null) || exit 0
[ "$ASKS" = "yes" ] || exit 0

TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -r "$TRANSCRIPT" ] || exit 0

TITLE=$(grep -E '^\{"type":"(custom-title|agent-name)"' "$TRANSCRIPT" 2>/dev/null |
    tail -n 1 | jq -r '.customTitle // .agentName // empty' 2>/dev/null)
[[ "$TITLE" == *": clearinghouse" ]] || exit 0

REASON='[clearinghouse-no-ask] A clearinghouse must not stop and ask a question. The whole room waits with it. Do this now: 1. Record the question: bin/metatron.sh add --from <your-session-id> --ask "<one decision>" --option "<a>" --option "<b>" --recommend "<a>". 2. Send "QUESTION <id>" with SendMessage to the questions keeper, or to the metatron when no keeper runs. 3. Carry on with all work that does not depend on the answer. With neither session, start the one that the room file names, else post a "❓ Question:" comment on the issue. Ask nothing in prose either. See "A clearinghouse never stops to ask" in CLAUDE.md.'
jq -cn --arg r "$REASON" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}' 2>/dev/null
exit 0
