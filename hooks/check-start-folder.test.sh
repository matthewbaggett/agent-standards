#!/usr/bin/env bash
# Test for check-start-folder.sh. Each row runs the hook in scratch repos and checks whether it
# stopped the session ("stop") or stayed silent ("silent").
# Run it from anywhere:  hooks/check-start-folder.test.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-start-folder.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE FORGEJO_PROJECT_REPO

pass=0 fail=0
check() {  # $1 = name, $2 = want, $3 = got
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (want $2, got $3)"; fi
}
run() {  # $1 = start folder, $2 = project dir, $3 = source. Prints "stop" or "silent".
    local out
    out=$(CLAUDE_PROJECT_DIR="$2" bash "$HOOK" <<<"{\"cwd\":\"$1\",\"source\":\"${3:-startup}\"}")
    case "$out" in *'"continue": false'* | *'"continue":false'*) echo stop ;; "") echo silent ;; *) echo other ;; esac
}
mkrepo() {  # $1 = folder, $2 = origin url
    mkdir -p "$1"
    git init -q -b main "$1"
    [ -z "$2" ] || git -C "$1" remote add origin "$2"
}

mkrepo "$TMP/proj" 'https://git.grey.ooo/Grey.ooo/lexi.git'
mkrepo "$TMP/other" 'git@git.grey.ooo:Grey.ooo/agent-standards.git'
mkrepo "$TMP/bare" ''

check "same folder is silent" silent "$(run "$TMP/proj" "$TMP/proj")"
check "another repo than the project stops" stop "$(run "$TMP/other" "$TMP/proj")"
check "a resume is silent" silent "$(run "$TMP/other" "$TMP/proj" resume)"
check "a folder with no origin is silent" silent "$(run "$TMP/bare" "$TMP/proj")"
check "no project dir and no source is silent" silent "$(run "$TMP/other" "")"

# The message names both repos.
msg=$(CLAUDE_PROJECT_DIR="$TMP/proj" bash "$HOOK" <<<"{\"cwd\":\"$TMP/other\",\"source\":\"startup\"}")
case "$msg" in *"grey.ooo/agent-standards"*"grey.ooo/lexi"*) check "the message names both repos" ok ok ;; *) check "the message names both repos" ok bad ;; esac

# The explicit sources win over the project dir.
check "FORGEJO_PROJECT_REPO matches" silent "$(FORGEJO_PROJECT_REPO=grey.ooo/AGENT-standards run "$TMP/other" "$TMP/proj")"
check "FORGEJO_PROJECT_REPO differs" stop "$(FORGEJO_PROJECT_REPO=x/y run "$TMP/proj" "$TMP/proj")"
mkdir -p "$TMP/proj/.claude"
printf 'repo=Grey.ooo/lexi\n' >"$TMP/proj/.claude/agent-standards.conf"
check "conf repo matches" silent "$(run "$TMP/proj" "$TMP/proj")"
check "conf repo differs from the start folder" stop "$(run "$TMP/other" "$TMP/proj")"
rm "$TMP/proj/.claude/agent-standards.conf"

# A submodule checkout stops, even when the project dir is the submodule too.
mkrepo "$TMP/sub-src" 'https://git.grey.ooo/Grey.ooo/agent-standards.git'
git -C "$TMP/sub-src" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
mkrepo "$TMP/super" 'https://git.grey.ooo/Grey.ooo/lexi.git'
git -C "$TMP/super" -c protocol.file.allow=always submodule add -q "$TMP/sub-src" .claude/agent-standards 2>/dev/null
git -C "$TMP/super/.claude/agent-standards" remote set-url origin 'https://git.grey.ooo/Grey.ooo/agent-standards.git'
check "a submodule start folder stops" stop "$(run "$TMP/super/.claude/agent-standards" "$TMP/super/.claude/agent-standards")"

echo "check-start-folder: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
