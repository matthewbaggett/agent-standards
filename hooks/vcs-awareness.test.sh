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
for t in bash cat grep head git dirname uname sed tr cksum date jq sort cut; do
    p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$base/$t"
done
fakebin="$TMP/fake"
mkdir -p "$fakebin"

run() {  # $1 = extra PATH dir, or empty
    CLAUDE_PROJECT_DIR="$proj" PATH="${1:+$1:}$base" bash "$HOOK" </dev/null
}

# A fake vcs. FAKE_VCS_VERSION, FAKE_VALE, and FAKE_GIT set what it reports.
cat >"$fakebin/vcs" <<'FAKE'
#!/bin/sh
case "$1" in
    --version) echo "${FAKE_VCS_VERSION:-v0.0.13}" ;;
    vale) exit "${FAKE_VALE:-0}" ;;
    git) exit "${FAKE_GIT:-0}" ;;
esac
FAKE
chmod +x "$fakebin/vcs"

# vcs present, project unwired: the primer, and a self-test that asks for fixes.
out=$(run "$fakebin")
check "installed: names the version" yes "$(has "$out" "v0.0.13")"
check "installed: names vcs git commit" yes "$(has "$out" 'vcs git commit')"
# shellcheck disable=SC2016
check "installed: bans gh" yes "$(has "$out" 'Never use `gh`')"
check "installed: no missing note" no "$(has "$out" 'NOT on PATH')"
check "unwired: self-test runs" yes "$(has "$out" 'VCS SELF-TEST:')"
# shellcheck disable=SC2016
check "unwired: flags the missing pin" yes "$(has "$out" 'has no `vcs` pin')"
check "unwired: flags the missing hk.pkl" yes "$(has "$out" 'no hk.pkl')"
check "unwired: flags the missing sign-in" yes "$(has "$out" 'no forge sign-in')"

# The fake binary reports old versions, so turn the version floor off until its own cases.
export VCS_STANDARDS_MISE=/dev/null

# A fully wired project: nothing to fix.
healthy="$TMP/healthy"
mkdir -p "$healthy"
git -C "$healthy" init -q
printf '"github:matthewbaggett/vcs" = { version = "0.0.13", rename_exe = "vcs" }\n' >"$healthy/mise.toml"
printf 'vcs-installed\nvcs vale --version\n' >"$healthy/hk.pkl"
printf '#!/bin/sh\n' >"$fakebin/hk"
chmod +x "$fakebin/hk"
hookfile=$(git -C "$healthy" rev-parse --git-path hooks/pre-commit)
case "$hookfile" in /*) ;; *) hookfile="$healthy/$hookfile" ;; esac
mkdir -p "$(dirname "$hookfile")"
printf '#!/bin/sh\n' >"$hookfile"
chmod +x "$hookfile"
runh() {  # Run the hook in the healthy project, with a token set. Extra env goes before the call.
    CLAUDE_PROJECT_DIR="$healthy" VCS_TOKEN=x PATH="$fakebin:$base" bash "$HOOK" </dev/null
}
out=$(runh)
check "healthy: nothing to fix" yes "$(has "$out" '0 to fix')"
check "healthy: no FIX line" no "$(has "$out" '[FIX]')"

# A pin older than the pin of agent-standards, in each of the two forms.
floorfile="$TMP/floor.toml"
printf '"github:matthewbaggett/vcs" = { version = "0.0.18", rename_exe = "vcs" }\n' >"$floorfile"
out=$(VCS_STANDARDS_MISE="$floorfile" runh)
check "old pin, table form: flagged" yes "$(has "$out" 'expect 0.0.18 or newer')"
cp "$healthy/mise.toml" "$TMP/pin.bak"
printf '"github:matthewbaggett/vcs" = "0.0.9"\n' >"$healthy/mise.toml"
out=$(VCS_STANDARDS_MISE="$floorfile" FAKE_VCS_VERSION=v0.0.9 runh)
check "old pin, string form: flagged" yes "$(has "$out" 'pins vcs 0.0.9')"
out=$(VCS_STANDARDS_MISE=/dev/null runh)
check "string form: compared with the installed version" yes "$(has "$out" 'pins 0.0.9')"
cp "$TMP/pin.bak" "$healthy/mise.toml"

# One broken part at a time.
out=$(FAKE_VCS_VERSION=v0.0.10 runh)
check "old version: says mise install" yes "$(has "$out" 'pins 0.0.13')"
out=$(FAKE_VALE=64 runh)
check "no vale verb: flagged" yes "$(has "$out" 'has no such verb')"
out=$(FAKE_GIT=1 runh)
check "git verb fails: flagged" yes "$(has "$out" 'vcs fails on')"
rm -f "$hookfile"
out=$(runh)
check "no git hook: asks for mise run hooks" yes "$(has "$out" 'mise run hooks')"
rm -f "$fakebin/vcs" "$fakebin/hk"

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
