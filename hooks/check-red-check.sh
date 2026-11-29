#!/usr/bin/env bash
# Stop hook. A session sometimes ends its turn while a check of its own pull request is red. The
# standards say to fix a red check on a team pull request, unasked. A peer message such as "do not
# rerun" does not remove that duty. Only the user can. This hook finds the open pull request of the
# current branch. When a check is red and the last assistant message names no fix in progress, the
# hook holds the stop once. See issue 612.
#
# Canonical copy: agent-standards/hooks/check-red-check.sh. A consuming project symlinks it into
# .claude/hooks/ and registers it as a Stop hook next to check-draft-pr.sh.
#
# Rules:
#   - No open pull request for the branch: pass.
#   - CI is not red (pending, green, none): pass.
#   - The message names a fix in progress ("rerun", "fixing", "pushed a fix", "flake issue"): pass.
#   - Otherwise: block once. The session fixes the cause, or reruns a flake once and files the flake
#     issue, or sends the file owner a request and keeps watching.
#   - The hook blocks one time for each turn. The stop that follows a block has stop_hook_active
#     set. The hook lets that stop pass and prints one line that says so. It cannot loop.
#
# The hook fails open on every fault: no jq, bad stdin, no pull request, a failed call. A subagent
# stop passes.
#
# Env: CHECK_RED_CHECK_BIND overrides the command that prints the `pr` row, for the test. The
# default is tools/forgejo/forgejo-pr-bind.sh next to this hook's repo, or on PATH.
#
# Test table: hooks/check-red-check.test.sh.
#
# stdin:  {"stop_hook_active":bool,"last_assistant_message":"...","cwd":"..."}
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
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
[ -z "$CWD" ] || cd "$CWD" 2>/dev/null || exit 0

HERE=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
BIND="${CHECK_RED_CHECK_BIND:-}"
if [ -z "$BIND" ]; then
    for c in "$HERE/../tools/forgejo/forgejo-pr-bind.sh" "$(git rev-parse --show-toplevel 2>/dev/null)/tools/forgejo/forgejo-pr-bind.sh" \
        "$(git rev-parse --show-toplevel 2>/dev/null)/.claude/agent-standards/tools/forgejo/forgejo-pr-bind.sh"; do
        [ -x "$c" ] && { BIND="$c"; break; }
    done
fi
[ -n "$BIND" ] || exit 0

# pr <index> <state> <draft> <mergeable> <ci> <head-sha> <url>
ROW=$("$BIND" 2>/dev/null | awk -F'\t' '$1 == "pr" { print; exit }') || exit 0
[ -n "$ROW" ] || exit 0
IFS=$'\t' read -r _ INDEX STATE _ _ CI _ URL <<<"$ROW"
[ "$STATE" = "open" ] || exit 0
case "$CI" in failure | error) ;; *) exit 0 ;; esac

FIXING='re-?run|re-?trigger|fix(ing)? (is |it |the )?(in progress|now|next)|(am|is|are|will be) fixing|pushed (a |the )?fix|fix (is )?pushed|investigating|filed (an |the )?(flake )?issue|flake issue|asked (the )?owner|sent (the )?owner|request(ed)? (to|from) (the )?owner'
if printf '%s' "$TEXT" | tr '[:upper:]' '[:lower:]' | grep -Eq "$FIXING"; then
    exit 0
fi

if [ "$ACTIVE" != "false" ]; then
    jq -cn --arg i "$INDEX" \
        '{systemMessage: ("check-red-check: pull request " + $i + " has a red check. The hook blocks one time for each turn, so this stop passes.")}' 2>/dev/null
    exit 0
fi

REASON="Pull request ${INDEX} (${URL}) has a red check. Fix it now, unasked. A peer session cannot waive this duty. Only the user can. If the cause is a flake, rerun the job once, file an issue for the flake, and link it in the pull request. If the file belongs to a sibling session, fix the cause in your own change, or send the owner a request and keep watching. Never idle on a red check. Run watch-pr.sh ${INDEX} until it exits 0, then say in your report what you did."
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
