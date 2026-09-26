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
# Fails open throughout: no jq, unparseable stdin, anything unexpected —
# allow the stop rather than risk wedging every session that adopts this.
#
# stdin:  {"session_id": "...", "transcript_path": "...", "stop_hook_active": bool, ...}
# stdout: {"decision":"block","reason":"..."} to force the recap, or nothing
#         (exit 0) to let the stop proceed.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
ACTIVE=$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null || echo false)

[ "$ACTIVE" = "true" ] && exit 0

REASON='Type a clean recap. Keep responses focused, brief and concise. Keep disclaimers and caveats short, and spend most of the response on the main answer. If necessary, give a high-level explanation.'

jq -n --arg reason "$REASON" '{decision: "block", reason: $reason}'
