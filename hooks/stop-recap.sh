#!/usr/bin/env bash
# Stop hook — before Claude actually ends a turn, make it write one clean,
# concise recap instead of trailing off with padding, restated context, or an
# over-long list of caveats. Backs the "Answering style" section in CLAUDE.md
# with an enforcement point, rather than leaving it as prose Claude can drift
# from over a long session.
#
# How the loop guard works: a Stop hook can force one more turn by replying
# with {"decision":"block", "reason": "..."} — the reason is fed back to
# Claude as an instruction, and Claude's next attempt to stop fires this hook
# again. Without a guard that's infinite (block → recap → try to stop →
# blocked again → ...). `stop_hook_active` in the hook's stdin JSON is true
# exactly when the current stop attempt is itself the follow-up to an earlier
# block from this hook, so checking it caps the nudge at once per turn: the
# first stop attempt gets blocked with the recap instruction, the second
# (after Claude has written the recap) is let through.
#
# Three more gates come before the block. They stop the nudge when the turn
# doesn't need it:
#
# - Loop turn. A turn that the /triage-loop command started never gets the nudge.
#   The skill defines its own report, with required lines. The hook that checks
#   those lines is hooks/triage-loop-stop.sh. It blocks a report that lacks the
#   `Main CI:` line or the `Beads walked:` line, and names the line. The hook
#   finds the turn starter in the transcript, the same way that hook does.
#
# - Opt-out. The user can tell the hook to stop in this session, for example
#   with the words "stop the recap." The hook then stays quiet until the
#   session ends. The hook keeps no state of its own. So it reads
#   transcript_path each time, and it looks for a user message that matches
#   a "stop + recap" pattern. The match is on words only. It can miss an
#   unusual phrase. A miss only causes one more nudge, and that's the safe
#   way to fail.
#
# - Shape check. The hook doesn't block when the last assistant message
#   already looks like a recap. A short message looks like a recap. So does
#   a long message that ends in a short paragraph. Only a long message with
#   no short last paragraph gets the nudge. The hook gets only metadata on
#   stdin, not the message text. So it reads this text from transcript_path
#   too.
#
# The hook fails open on all errors. Examples are no jq, bad stdin, a missing
# transcript, or a transcript that it can't read. On an error, the hook lets
# the stop continue. A hook that blocks on its own fault can stop every
# session that uses it.
#
# stdin:  {"session_id": "...", "transcript_path": "...", "stop_hook_active": bool, ...}
# stdout: {"decision":"block","reason":"..."} to force the recap, or nothing
#         (exit 0) to let the stop proceed.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
ACTIVE=$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null || echo false)

[ "$ACTIVE" = "true" ] && exit 0

TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null || true)

# One read of the transcript gives the data for the two gates below. The
# opt-out gate gets the text of each user message. The shape check gets the
# text of the last assistant message. The `.message.content` field is a
# string or an array of content blocks. The txt() helper reads both forms.
# A missing or bad transcript gives empty fields, not an error.
SUMMARY='{}'
if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
    SUMMARY=$(jq -s '
        def txt: (.content) as $c
            | if ($c | type) == "string" then $c
              elif ($c | type) == "array" then ([$c[]? | select(.type == "text") | .text] | join("\n\n"))
              else "" end;
        def toolonly: type == "array" and length > 0 and all(.[]; .type == "tool_result");
        [ .[] | select((.type == "user" or .type == "assistant") and .isSidechain != true) ] as $e
        | ([range(0; $e | length)] | map(select(
              $e[.] as $x | $x.type == "user"
              and ($x.message.content | toolonly | not)
              and (($x.isMeta != true) or ($x.turnPosition != null))
          )) | last) as $s
        | {
            loop_turn: (if $s == null then false
                else ($e[$s].message | txt | test("^\\s*<command-message>[^<]*</command-message>[\\s\\S]*<command-name>/?([A-Za-z0-9_-]+:)?triage-loop</command-name>")) end),
            user_text: ([.[] | select(.type == "user") | (.message | txt)] | join("\n")),
            last_assistant_text: (([.[] | select(.type == "assistant") | (.message | txt)] | last) // "")
        }
    ' "$TRANSCRIPT" 2>/dev/null)
    [ -z "$SUMMARY" ] && SUMMARY='{}'
fi

# --- Loop turn. A /triage-loop round owns its output. Never ask for a recap. ---
# The round report has fixed lines, and a recap request can push them out. The line check
# for that report lives in hooks/triage-loop-stop.sh. This hook only steps aside. See
# issue 265.
[ "$(printf '%s' "$SUMMARY" | jq -r '.loop_turn // false' 2>/dev/null)" = "true" ] && exit 0

# --- Opt-out. Stay quiet after the user tells the hook to stop. ---
OPT_OUT_PATTERN='(stop|quit|enough with|no more|don.?t want|doesn.?t need)[^.!?]{0,30}recap|recap[^.!?]{0,30}(annoying|noise|nagging|stop|enough)'
USER_TEXT=$(printf '%s' "$SUMMARY" | jq -r '.user_text // empty' 2>/dev/null || true)
printf '%s' "$USER_TEXT" | grep -qiE "$OPT_OUT_PATTERN" && exit 0

# --- Shape check. Let the stop continue when the last message is a recap. ---
LAST_ASSISTANT_TEXT=$(printf '%s' "$SUMMARY" | jq -r '.last_assistant_text // empty' 2>/dev/null || true)

# A message of this length or less is short enough to be its own recap.
SHORT_MSG_CHARS=500
# A longer message is a recap when its last paragraph is this length or less.
SHORT_TAIL_CHARS=350

total_len=${#LAST_ASSISTANT_TEXT}
tail_para=$(printf '%s' "$LAST_ASSISTANT_TEXT" | awk -v RS='' '{p = $0} END{print p}')
tail_len=${#tail_para}

if [ "$total_len" -le "$SHORT_MSG_CHARS" ]; then
    exit 0
elif [ "$tail_len" -le "$SHORT_TAIL_CHARS" ] && [ "$tail_len" -lt "$total_len" ]; then
    exit 0
fi

REASON='Type a clean recap. Keep responses focused, brief and concise. Keep disclaimers and caveats short, and spend most of the response on the main answer. If necessary, give a high-level explanation.'

jq -n --arg reason "$REASON" '{decision: "block", reason: $reason}'
