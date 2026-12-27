#!/usr/bin/env bash
# Stop hook. A session sometimes ends its turn with the pull request of its branch still a draft,
# while CI is green and the work is done. The owner then has to ask why. This hook finds the open
# pull request of the current branch. When it is a draft, CI is green, and the last assistant
# message names no open work, the hook holds the stop once. See issues 454 and 455.
#
# Canonical copy: agent-standards/hooks/check-draft-pr.sh. A consuming project symlinks it into
# .claude/hooks/ and registers it as a Stop hook next to check-named-work.sh.
#
# Rules:
#   - No open pull request for the branch: pass.
#   - Not a draft: pass.
#   - CI is not green (pending, red, none): pass. The session is still watching CI. A red check is
#     a fix to push, and the session does it unasked.
#   - The message names open work ("still a draft", "not complete", "unfinished", "work remains"):
#     pass. The pull request description must name the same work.
#   - The message says that the PR patrol has the pull request ("handed it to the patrol"): pass.
#     The patrol marks it ready.
#   - Otherwise: block once. The session runs `vcs pr ready <n>`, or names the open work.
#   - The hook blocks one time for each turn. The stop that follows a block has stop_hook_active
#     set. The hook lets that stop pass and prints one line that says so. It cannot loop.
#
# The hook fails open on every fault: no jq, bad stdin, no pull request, a failed call. A subagent
# stop passes.
#
# Env: CHECK_DRAFT_PR_BIND overrides the command that prints the `pr` row, for the test. The
# default is `vcs pr bind`, with the binary from $VCS_BIN or PATH.
#
# Test table: hooks/check-draft-pr.test.sh.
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

if [ -n "${CHECK_DRAFT_PR_BIND:-}" ]; then
    BIND=("$CHECK_DRAFT_PR_BIND")
else
    VBIN="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
    [ -n "$VBIN" ] && [ -x "$VBIN" ] || exit 0
    BIND=("$VBIN" pr bind)
fi

# pr <index> <state> <draft> <mergeable> <ci> <head-sha> <url>
ROW=$("${BIND[@]}" 2>/dev/null | awk -F'\t' '$1 == "pr" { print; exit }') || exit 0
[ -n "$ROW" ] || exit 0
IFS=$'\t' read -r _ INDEX STATE DRAFT _ CI _ URL <<<"$ROW"
[ "$STATE" = "open" ] && [ "$DRAFT" = "true" ] && [ "$CI" = "success" ] || exit 0

OPEN_WORK='still (a )?draft|keep(s|ing)? (it|this|the pull request) (as )?(a )?draft|not (yet )?(complete|finished|done)|unfinished|work remains|remaining work|missing work|handed (it|this|(the )?(pull request|pr)( #?[0-9]+)?|#[0-9]+) (over )?to the (pr[ -])?patrol|patrol (has )?(taken|took) (it|this|the pull request|pr|#)'
if grep -Eq "$OPEN_WORK" <<<"$(printf '%s' "$TEXT" | tr '[:upper:]' '[:lower:]')"; then
    exit 0
fi

if [ "$ACTIVE" != "false" ]; then
    jq -cn --arg i "$INDEX" \
        '{systemMessage: ("check-draft-pr: pull request " + $i + " is still a draft with green CI. The hook blocks one time for each turn, so this stop passes.")}' 2>/dev/null
    exit 0
fi

REASON="Pull request ${INDEX} (${URL}) is a draft and CI is green. If the work is complete and the local gate passed, run vcs pr ready ${INDEX} now. That step is part of the task and needs no new go-ahead. If work remains, name that work in the pull request description and in your report. Then say in the wrap-up whether the pull request is draft or ready."
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
