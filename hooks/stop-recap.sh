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
# Two more gates sit in front of the block, so it stops nagging once it's not
# needed, rather than firing on every single stop:
#
# - Opt-out: if the user has already pushed back on recaps this session (e.g.
#   "stop the recap", "stop doing that"), stay quiet for the rest of it. The
#   hook has no persistent state of its own, so this is read fresh each time
#   by scanning transcript_path for a user message matching a "stop/enough +
#   recap" pattern. Best-effort word matching, not real language
#   understanding — it can miss unusual phrasing, but false negatives just
#   mean one extra nudge, which is the safe direction to fail in.
#
# - Shape check: if the last assistant message already reads like a recap —
#   short overall, or long but tapering into a short closing paragraph —
#   don't block. Only a long message with no short trailing summary gets the
#   nudge. This is also read from transcript_path, since the hook is only
#   given stdin metadata, not the message body.
#
# Fails open throughout: no jq, unparseable stdin, a missing or unreadable
# transcript, anything unexpected — allow the stop rather than risk wedging
# every session that adopts this.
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

# One slurp of the transcript feeds both gates below: every user message's
# text (for the opt-out scan) and the last assistant message's text (for the
# shape check). `.message.content` is either a bare string or an array of
# content blocks depending on turn shape, hence the txt() helper. A missing
# or malformed transcript just yields empty fields below, not an error.
SUMMARY='{}'
if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
    SUMMARY=$(jq -s '
        def txt: (.content) as $c
            | if ($c | type) == "string" then $c
              elif ($c | type) == "array" then ([$c[]? | select(.type == "text") | .text] | join("\n\n"))
              else "" end;
        {
            user_text: ([.[] | select(.type == "user") | (.message | txt)] | join("\n")),
            last_assistant_text: (([.[] | select(.type == "assistant") | (.message | txt)] | last) // "")
        }
    ' "$TRANSCRIPT" 2>/dev/null)
    [ -z "$SUMMARY" ] && SUMMARY='{}'
fi

# --- opt-out: once the user has pushed back on recaps this session, go quiet ---
OPT_OUT_PATTERN='(stop|quit|enough with|no more|don.?t want|doesn.?t need)[^.!?]{0,30}recap|recap[^.!?]{0,30}(annoying|noise|nagging|stop|enough)'
USER_TEXT=$(printf '%s' "$SUMMARY" | jq -r '.user_text // empty' 2>/dev/null || true)
printf '%s' "$USER_TEXT" | grep -qiE "$OPT_OUT_PATTERN" && exit 0

# --- shape check: does the last assistant message already look like a recap? ---
LAST_ASSISTANT_TEXT=$(printf '%s' "$SUMMARY" | jq -r '.last_assistant_text // empty' 2>/dev/null || true)

# A message this short is already terse enough to count as its own recap.
SHORT_MSG_CHARS=500
# A closing paragraph this short, at the end of a longer message, reads as a
# summary even if the message overall doesn't clear SHORT_MSG_CHARS.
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
