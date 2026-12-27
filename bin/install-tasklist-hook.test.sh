#!/usr/bin/env bash
# Table test for install-tasklist-hook.sh. Each case builds a small project and runs the
# installer on it.
#
#   bin/install-tasklist-hook.test.sh
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "install-tasklist-hook.test: jq is not installed" >&2; exit 2; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL="$HERE/install-tasklist-hook.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0

# check <name> <command...>: the case passes when the command exits 0.
check() {
    local name=$1
    shift
    if "$@" >/dev/null 2>&1; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); echo "FAIL $name"
    fi
}

# has <project> <jq filter>: the filter is true for the settings file.
has() { jq -e "$2" "$1/.claude/settings.json"; }

old="\"\$CLAUDE_PROJECT_DIR\"/.claude/hooks/validate-tasklist.sh"

# old_project <dir> <other command>: a project with the retired entry. A second command, if
# given, shares the entry.
old_project() {
    mkdir -p "$1/.claude/hooks"
    jq -n --arg old "$old" --arg other "$2" '{
        model: "opus",
        hooks: {PreToolUse: [{matcher: "TodoWrite",
            hooks: ([$old, $other] | map(select(. != "") | {type: "command", command: .}))}]}
    }' >"$1/.claude/settings.json"
}

fresh="$TMP/fresh"
"$INSTALL" "$fresh" >/dev/null
check "fresh: reminder link"      test -L "$fresh/.claude/hooks/remind-tasklist.sh"
check "fresh: no retired link"    test ! -L "$fresh/.claude/hooks/validate-tasklist.sh"
check "fresh: no PreToolUse"      has "$fresh" '.hooks | has("PreToolUse") | not'
check "fresh: task tools on"      has "$fresh" '.env.CLAUDE_CODE_ENABLE_TASKS == "1"'

upgrade="$TMP/upgrade"
old_project "$upgrade" ""
ln -s ../agent-standards/hooks/validate-tasklist.sh "$upgrade/.claude/hooks/validate-tasklist.sh"
"$INSTALL" "$upgrade" >/dev/null
check "upgrade: link removed"     test ! -L "$upgrade/.claude/hooks/validate-tasklist.sh"
check "upgrade: entry removed"    has "$upgrade" '.hooks | has("PreToolUse") | not'
check "upgrade: own key kept"     has "$upgrade" '.model == "opus"'
"$INSTALL" "$upgrade" >/dev/null
check "upgrade: second run adds nothing" has "$upgrade" '.hooks.PostToolUse | length == 1'

shared="$TMP/shared"
old_project "$shared" "my-own-check"
"$INSTALL" "$shared" >/dev/null
check "shared: other command kept" has "$shared" '[.hooks.PreToolUse[].hooks[].command] == ["my-own-check"]'

own="$TMP/own"
old_project "$own" ""
echo '#!/bin/sh' >"$own/.claude/hooks/validate-tasklist.sh"
"$INSTALL" "$own" >/dev/null
check "own file: file kept"       test -f "$own/.claude/hooks/validate-tasklist.sh"
check "own file: entry kept"      has "$own" '.hooks.PreToolUse | length == 1'

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
