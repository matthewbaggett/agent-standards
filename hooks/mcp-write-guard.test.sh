#!/usr/bin/env bash
# Table test for mcp-write-guard.sh. Each row feeds one tool call to the hook and checks the
# verdict: "deny" when the hook refuses it, "allow" when it says nothing.
# Run it from anywhere:  hooks/mcp-write-guard.test.sh
# Needs jq.
set -uo pipefail
command -v jq >/dev/null 2>&1 || { echo "mcp-write-guard.test: jq is not installed" >&2; exit 2; }
HOOK="$(cd "$(dirname "$0")" && pwd)/mcp-write-guard.sh"
pass=0 fail=0
check() {  # expect, tool name, tool_input JSON
    local out v=allow
    out=$(jq -cn --arg t "$2" --argjson i "$3" '{tool_name:$t,tool_input:$i}' | "$HOOK")
    printf '%s' "$out" | grep -q '"deny"' && v=deny
    if [ "$v" = "$1" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1 expected, got $v: $2 $3"; fi
}
FOOT='{"title":"Fix","body":"Done.\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)"}'
CLEAN='{"title":"Fix","body":"Done."}'
# Attribution, in a tool that would otherwise pass.
check deny  mcp__forgejo__create_branch  "$FOOT"
check deny  mcp__gitea__create_file      '{"content":"x","message":"y\n\nCo-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"}'
check allow mcp__forgejo__create_branch  '{"name":"feature/x"}'
# Tracker writes go through the scripts.
check deny  mcp__forgejo-mcp__create_pull_request "$CLEAN"
check deny  mcp__forgejo__edit_pull_request       "$CLEAN"
check deny  mcp__forgejo__create_issue            "$CLEAN"
check deny  mcp__forgejo__create_issue_comment    '{"body":"ok"}'
check deny  mcp__gitea__add_issue_labels          '{"labels":[1]}'
check deny  mcp__gitea__create_milestone          '{"title":"m"}'
check deny  mcp__gitea__add_time                  '{"time":60}'
check deny  mcp__forgejo__merge_pull_request      '{"index":1}'
# The refusal names the vcs command first.
for pair in "mcp__forgejo__create_pull_request:vcs pr create" "mcp__forgejo__create_issue:vcs issue create" \
    "mcp__forgejo__create_issue_comment:vcs comment add" "mcp__gitea__add_issue_labels:vcs label create" \
    "mcp__gitea__create_milestone:vcs milestone create" "mcp__gitea__add_time:vcs time add"; do
    out=$(jq -cn --arg t "${pair%%:*}" --argjson i "$CLEAN" '{tool_name:$t,tool_input:$i}' | "$HOOK")
    if printf '%s' "$out" | grep -qF -- "${pair#*:}"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL refusal of ${pair%%:*} lacks ${pair#*:}"; fi
done
# Reads pass.
check allow mcp__forgejo__get_pull_request        '{"index":105}'
check allow mcp__forgejo__list_issues             '{}'
check allow mcp__forgejo__list_issue_comments     '{"index":1}'
check allow mcp__gitea__search_issues             '{"q":"x"}'
# Writes that no script covers pass.
check allow mcp__forgejo__create_file             '{"path":"a","content":"b"}'
# Other servers and plain tools are not this hook's business.
check allow mcp__linear__save_issue               "$FOOT"
check allow Bash                                  '{"command":"echo"}'
out=$(printf 'not json' | "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL junk input"; fi
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
