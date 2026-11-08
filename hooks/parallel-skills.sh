#!/usr/bin/env bash
# SessionStart hook: start the project's parallel skills with a fresh session.
#
# The project lists the skills in .claude/parallel-skills.conf, one skill for each line, with
# optional arguments. A fresh session in that project gets a context note for each skill with no
# recent start stamp.
# The note tells Claude to start each listed skill as its own session (a work chip), so the
# triage nurse and the PR patrol run beside the user's task, not under it.
#
# A hook can't start a session. Only Claude can, with the session tools. So this hook prints
# instructions, and Claude does the start. Stdout of a SessionStart hook is injected as context.
#
# Behaviour:
#   - No conf file: the default list, `triage-loop interactive` and `pr-patrol`.
#   - A conf file with no skill line: silent. This is the opt-out.
#   - Only a `startup` source acts. `resume`, `clear` and `compact` stay silent.
#   - A start stamp for each skill, not for each day. Claude writes the stamp after a start
#     succeeds, with `parallel-skills.sh --mark "<skill line>"`. The stamp is the epoch time under
#     ${XDG_STATE_HOME:-~/.local/state}/agent-standards/parallel-skills/<project key>/.
#   - The note names only the skills with no stamp younger than the cooldown, 900 seconds by
#     default (PARALLEL_SKILLS_COOLDOWN). The sessions that a start launches find the fresh stamp,
#     so they never fan out again. After the cooldown, a later session names the skill again.
#     Claude then checks for a live session first, so a live patrol is never doubled and a dead
#     patrol starts again the same day.
#   - A skill whose start fails has no stamp, so the next session retries it.
#   - PARALLEL_SKILLS_FORCE=1 ignores the stamps.
#   - Always exits 0. A hook must never be the reason a session fails to start.
#
# Canonical copy: agent-standards/hooks/parallel-skills.sh. Symlink it into .claude/hooks/.
# Register in .claude/settings.json (templates/parallel-skills.settings.json does this):
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/parallel-skills.sh","timeout":10}]}]}}
set -uo pipefail

project="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
root="$project"
# A linked worktree reduces to the main checkout, so every worktree shares the stamps.
case "$root" in
    */.claude/worktrees/*) root=${root%%/.claude/worktrees/*} ;;
esac
conf="$root/.claude/parallel-skills.conf"
state="${XDG_STATE_HOME:-$HOME/.local/state}/agent-standards/parallel-skills/$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
now=$(date +%s)

stamp_of() {  # $1 = skill line. Prints the path of that skill's start stamp.
    printf '%s/%s.started' "$state" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)"
}

# `--mark "<skill line>"`: record that a skill started. Claude calls this after start_session works.
if [ "${1:-}" = "--mark" ]; then
    [ -n "${2:-}" ] && mkdir -p "$state" 2>/dev/null && printf '%s\n' "$now" >"$(stamp_of "$2")" 2>/dev/null
    exit 0
fi

input=""
[ -t 0 ] || input=$(cat 2>/dev/null || true)

# Act on a fresh start only. An empty or unparsable input counts as a start, for a manual run.
source_kind="startup"
if [ -n "$input" ] && command -v jq >/dev/null 2>&1; then
    source_kind=$(printf '%s' "$input" | jq -r '.source // "startup"' 2>/dev/null || echo startup)
fi
[ "$source_kind" = "startup" ] || exit 0

# No conf file means the default list. A conf file with no skill line means none: the opt-out.
skills=()
if [ -f "$conf" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line%%#*}
        line=$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
        [ -n "$line" ] && skills+=("$line")
    done <"$conf"
else
    skills=("triage-loop interactive" "pr-patrol")
fi
[ "${#skills[@]}" -gt 0 ] || exit 0

# Keep a skill with no start stamp, or a stamp older than the cooldown. FORCE keeps every skill.
cooldown="${PARALLEL_SKILLS_COOLDOWN:-900}"
due=()
for s in "${skills[@]}"; do
    f=$(stamp_of "$s")
    at=$(cat "$f" 2>/dev/null || echo 0)
    case "$at" in '' | *[!0-9]*) at=0 ;; esac
    if [ "${PARALLEL_SKILLS_FORCE:-0}" = "1" ] || [ $((now - at)) -ge "$cooldown" ]; then
        due+=("$s")
    fi
done
[ "${#due[@]}" -gt 0 ] || exit 0

mark="$project/.claude/hooks/parallel-skills.sh"
printf 'PARALLEL SKILLS. The project asks for these skills to run in parallel, each in its own\n'
printf 'session. None has a start stamp from the last %s seconds:\n\n' "$cooldown"
for s in "${due[@]}"; do
    printf '  - /%s\n' "$s"
done
printf '\nStart stamp command, one call for each skill:  %s --mark "<skill line>"\n' "$mark"
cat <<'EOF'

When the user sends the first message, do this before the task itself:

1. Call `mcp__ccd_session_mgmt__list_sessions`. A skill that already has a live, unarchived
   session in this project needs no start. Match on the skill name in the session title or
   branch. Run the stamp command for it, so the next session skips the check for a while.
2. For each other skill, call `mcp__ccd_session__start_session` with `initiation`
   "user_asked" (the project's conf file is the standing request), `context` "fresh", and a
   brief of one line: "Run /<skill> <arguments> in this project." Use a short title.
   Load the tool first with ToolSearch if it is deferred.
3. Run the stamp command only after `start_session` reports that the session started. A start
   that fails gets no stamp, so the next session retries it.
4. Start a full session for each skill. Never run a skill in this session, and never as a
   subtask of the user's task. Use a subagent only as the fallback of step 5.
5. FALLBACK. If `start_session` is not available, or the call fails or is refused, start the
   skill as a background worker instead: call `Agent` with `run_in_background` true,
   `isolation` "worktree", and the one-line brief "Run /<skill> <arguments> in this project."
   Run the stamp command after the `Agent` call reports that the worker started. Retry the
   refused `start_session` call for no skill. A refusal is final for this turn.
6. Tell the user in one line which sessions or background workers started. Then do the
   user's task.

If neither `start_session` nor `Agent` is available, say so in one line, name the skills, and
carry on.
EOF
exit 0
