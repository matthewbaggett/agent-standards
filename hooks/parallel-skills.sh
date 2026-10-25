#!/usr/bin/env bash
# SessionStart hook: start the project's parallel skills with the first session of the day.
#
# The project lists the skills in .claude/parallel-skills.conf, one skill for each line, with
# optional arguments. The first session of the local day in that project gets a context note.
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
#   - Once for each project and each local day. A stamp file under
#     ${XDG_STATE_HOME:-~/.local/state}/agent-standards/parallel-skills/ holds the date.
#     The sessions that the first one starts find today's stamp, so they never fan out again.
#   - PARALLEL_SKILLS_FORCE=1 ignores the stamp.
#   - Always exits 0. A hook must never be the reason a session fails to start.
#
# Canonical copy: agent-standards/hooks/parallel-skills.sh. Symlink it into .claude/hooks/.
# Register in .claude/settings.json (templates/parallel-skills.settings.json does this):
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/parallel-skills.sh","timeout":10}]}]}}
set -uo pipefail

input=""
[ -t 0 ] || input=$(cat 2>/dev/null || true)

# Act on a fresh start only. An empty or unparsable input counts as a start, for a manual run.
source_kind="startup"
if [ -n "$input" ] && command -v jq >/dev/null 2>&1; then
    source_kind=$(printf '%s' "$input" | jq -r '.source // "startup"' 2>/dev/null || echo startup)
fi
[ "$source_kind" = "startup" ] || exit 0

root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
# A linked worktree reduces to the main checkout, so every worktree shares one stamp.
case "$root" in
    */.claude/worktrees/*) root=${root%%/.claude/worktrees/*} ;;
esac
conf="$root/.claude/parallel-skills.conf"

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

today=$(date +%F)
state="${XDG_STATE_HOME:-$HOME/.local/state}/agent-standards/parallel-skills"
key=$(printf '%s' "$root" | cksum | cut -d' ' -f1)
stamp="$state/$key.day"
if [ "${PARALLEL_SKILLS_FORCE:-0}" != "1" ] && [ -f "$stamp" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$today" ]; then
    exit 0
fi
mkdir -p "$state" 2>/dev/null && printf '%s\n' "$today" >"$stamp" 2>/dev/null

printf 'PARALLEL SKILLS. This is the first session of %s in this project. The project asks for\n' "$today"
printf 'these skills to run in parallel, each in its own session:\n\n'
for s in "${skills[@]}"; do
    printf '  - /%s\n' "$s"
done
cat <<'EOF'

When the user sends the first message, do this before the task itself:

1. Call `mcp__ccd_session_mgmt__list_sessions`. Skip a skill that already has a live,
   unarchived session in this project. Match on the skill name in the session title or branch.
2. For each remaining skill, call `mcp__ccd_session__start_session` with `initiation`
   "user_asked" (the project's conf file is the standing request), `context` "fresh", and a
   brief of one line: "Run /<skill> <arguments> in this project." Use a short title.
   Load the tool first with ToolSearch if it is deferred.
3. Start a full session for each skill. Never run a skill as a subagent or a subtask of the
   user's task, and never run it in this session.
4. Tell the user in one line which sessions started. Then do the user's task.

If `start_session` is not available, say so in one line, name the skills, and carry on.
EOF
exit 0
