#!/usr/bin/env bash
# Test for vcs-awareness.sh. Each row runs the hook in a scratch git repo, with a fake PATH, and
# checks which note it printed.
# Run it from anywhere:  hooks/vcs-awareness.test.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/vcs-awareness.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0
check() {  # $1 = name, $2 = want, $3 = got
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (want $2, got $3)"; fi
}
has() {  # $1 = text, $2 = needle. Prints yes or no.
    case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac
}

proj="$TMP/proj"
mkdir -p "$proj"
git -C "$proj" init -q

# A PATH with the basic tools and nothing else, so `vcs` and `mise` are absent unless a row adds them.
base="$TMP/base"
mkdir -p "$base"
for t in bash cat grep head git dirname uname sed tr cksum date jq; do
    p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$base/$t"
done
fakebin="$TMP/fake"
mkdir -p "$fakebin"

run() {  # $1 = extra PATH dir, or empty
    CLAUDE_PROJECT_DIR="$proj" PATH="${1:+$1:}$base" bash "$HOOK" </dev/null
}

# vcs present: the primer.
printf '#!/bin/sh\necho "vcs 9.9.9"\n' >"$fakebin/vcs"
chmod +x "$fakebin/vcs"
out=$(run "$fakebin")
check "installed: names the version" yes "$(has "$out" "vcs 9.9.9")"
check "installed: names vcs git commit" yes "$(has "$out" 'vcs git commit')"
# shellcheck disable=SC2016
check "installed: bans gh" yes "$(has "$out" 'Never use `gh`')"
check "installed: no missing note" no "$(has "$out" 'NOT on PATH')"
rm -f "$fakebin/vcs"

# vcs missing, no mise.
out=$(run "")
check "missing, no mise: says not on PATH" yes "$(has "$out" 'NOT on PATH')"
check "missing, no mise: names mise as the cause" yes "$(has "$out" 'mise is not installed')"
check "missing: forbids the bare git fallback" yes "$(has "$out" 'Do not fall back')"

# vcs missing, mise present, project pins nothing.
printf '#!/bin/sh\nexit 1\n' >"$fakebin/mise"
chmod +x "$fakebin/mise"
out=$(run "$fakebin")
check "missing, unpinned: says to pin it" yes "$(has "$out" 'does not pin')"
check "missing, unpinned: points at the template" yes "$(has "$out" 'templates/mise.toml')"

# vcs missing, mise present, project pins it.
printf '[tools]\n"github:matthewbaggett/vcs" = { version = "0.0.13", rename_exe = "vcs" }\n' >"$proj/mise.toml"
out=$(run "$fakebin")
# shellcheck disable=SC2016
check "missing, pinned: says to run mise install" yes "$(has "$out" 'Run `mise install`')"

# mise knows vcs but PATH does not.
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$1" = which ] && echo /x/vcs && exit 0\nexit 1\n' >"$fakebin/mise"
out=$(run "$fakebin")
check "mise has it, shell does not: says mise exec" yes "$(has "$out" 'mise exec')"

# Off switch, and a directory with no git repository.
out=$(VCS_AWARENESS=off CLAUDE_PROJECT_DIR="$proj" PATH="$base" bash "$HOOK" </dev/null)
check "off switch is silent" "" "$out"
nogit="$TMP/nogit"
mkdir -p "$nogit"
out=$(CLAUDE_PROJECT_DIR="$nogit" PATH="$base" GIT_CEILING_DIRECTORIES="$TMP" bash "$HOOK" </dev/null)
check "no git repo is silent" "" "$out"

echo "vcs-awareness: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
