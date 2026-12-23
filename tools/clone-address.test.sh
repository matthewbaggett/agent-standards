#!/usr/bin/env bash
# Test table for tools/clone-address.sh. Run it from anywhere:
#   tools/clone-address.test.sh
# An `ssh` stub stands in for the real one. Exit 0 = every case passed.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT="$HERE/clone-address.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# A folder with bash alone. The folder of the real bash can hold ssh too.
BASHDIR="$TMP/bash"
mkdir -p "$TMP/good" "$TMP/bad" "$TMP/none" "$BASHDIR"
ln -s "$BASH" "$BASHDIR/bash"
printf '#!/bin/sh\necho "$@" >"%s/args"\nexit 0\n' "$TMP" >"$TMP/good/ssh"
printf '#!/bin/sh\nexit 255\n' >"$TMP/bad/ssh"
chmod +x "$TMP/good/ssh" "$TMP/bad/ssh"

run() {  # <stub folder> <args...>: sets out and rc. PATH holds the stub and bash only.
    local d=$1
    shift
    out=$(env PATH="$d:$BASHDIR" "$BASH" "$SCRIPT" "$@" 2>&1)
    rc=$?
}

# --- The SSH check succeeds: the SSH address ------------------------------------------
run "$TMP/good" git.grey.ooo Grey.ooo/agent-standards
[ "$rc" -eq 0 ]; expect "ssh ok: exit 0" $?
[ "$out" = "ssh://git@git.grey.ooo:222/Grey.ooo/agent-standards.git" ]; expect "ssh ok: ssh address" $?
grep -q -- '-T' "$TMP/args"; expect "ssh ok: runs ssh -T" $?
grep -q 'git@git.grey.ooo' "$TMP/args"; expect "ssh ok: targets git@host" $?

# --- Port 22 prints the short form ----------------------------------------------------
run "$TMP/good" example.test o/r.git 22
[ "$out" = "git@example.test:o/r.git" ]; expect "ssh ok, port 22: scp form" $?

# --- The SSH check fails: the HTTPS address -------------------------------------------
run "$TMP/bad" git.grey.ooo Grey.ooo/agent-standards
[ "$rc" -eq 0 ]; expect "ssh fails: exit 0" $?
[ "$out" = "https://git.grey.ooo/Grey.ooo/agent-standards.git" ]; expect "ssh fails: https address" $?

# --- No ssh binary: the HTTPS address -------------------------------------------------
run "$TMP/none" git.grey.ooo Grey.ooo/agent-standards
[ "$out" = "https://git.grey.ooo/Grey.ooo/agent-standards.git" ]; expect "no ssh: https address" $?

# --- Missing arguments ----------------------------------------------------------------
run "$TMP/good" git.grey.ooo
[ "$rc" -eq 2 ]; expect "no repo: exit 2" $?

echo "clone-address.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
