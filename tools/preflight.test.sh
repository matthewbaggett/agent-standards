#!/usr/bin/env bash
# Test table for tools/preflight.sh. Run it from anywhere:
#   tools/preflight.test.sh
# PATH holds only stubs and the plain tools the script needs, so a tool that a case leaves out
# is truly absent. Exit 0 = every case passed.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail
# A BASH_ENV file runs in each child shell and can put the real tools back on PATH.
unset BASH_ENV

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT="$HERE/preflight.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# A bin folder with the plain tools. Each case adds its stubs.
newbin() {
    local b="$TMP/$1" t
    mkdir -p "$b"
    for t in sed grep uname cat tr; do ln -s "$(command -v "$t")" "$b/$t"; done
    printf '%s' "$b"
}
stub() {  # <bin> <name> <login output>
    printf '#!/bin/sh\nprintf "%%s" "%s"\n' "$3" >"$1/$2"
    chmod +x "$1/$2"
}
run() {  # <bin> [env...]: runs preflight, sets out and rc
    local b=$1
    shift
    out=$(env PATH="$b" "$@" "$BASH" "$SCRIPT" 2>&1)
    rc=$?
}

# --- Everything present with a login: silent, exit 0 ---------------------------------
b=$(newbin all)
stub "$b" jq ""
stub "$b" fj "grey https://git.grey.ooo robot"
stub "$b" tea "grey https://git.grey.ooo robot"
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 0 ]; expect "all present: exit 0" $?
[ -z "$out" ]; expect "all present: silent" $?

# --- Nothing installed: one line for each tool, with the brew command ------------------
b=$(newbin none)
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 1 ]; expect "none: exit 1" $?
printf '%s' "$out" | grep -q 'jq is not installed. Run: brew install jq'; expect "none: names jq and its command" $?
printf '%s' "$out" | grep -q 'fj is not installed. Run: brew install forgejo-cli'; expect "none: names fj and its command" $?
printf '%s' "$out" | grep -q 'tea is not installed. Run: brew install tea'; expect "none: names tea and its command" $?
[ "$(printf '%s\n' "$out" | grep -c .)" -eq 3 ]; expect "none: three lines, no login line" $?

# --- The package command follows the host ---------------------------------------------
run "$b" PREFLIGHT_PKG=apt
printf '%s' "$out" | grep -q 'jq is not installed. Run: sudo apt-get install jq'; expect "apt: jq command" $?
printf '%s' "$out" | grep -q 'cargo install forgejo-cli'; expect "apt: fj command" $?

# --- Only jq missing -------------------------------------------------------------------
b=$(newbin nojq)
stub "$b" fj "grey https://git.grey.ooo robot"
stub "$b" tea "grey https://git.grey.ooo robot"
run "$b" PREFLIGHT_PKG=brew
[ "$(printf '%s\n' "$out" | grep -c .)" -eq 1 ]; expect "no jq: one line" $?
printf '%s' "$out" | grep -q 'jq is not installed'; expect "no jq: names jq" $?

# --- Both tools present, both logins empty: one login warning ---------------------------
b=$(newbin nologin)
stub "$b" jq ""
stub "$b" fj ""
stub "$b" tea ""
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 1 ]; expect "no login: exit 1" $?
printf '%s' "$out" | grep -q 'neither fj nor tea holds a login'; expect "no login: warns" $?
[ "$(printf '%s\n' "$out" | grep -c .)" -eq 1 ]; expect "no login: one line" $?

# --- One login is enough ---------------------------------------------------------------
stub "$b" tea "grey https://git.grey.ooo robot"
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 0 ]; expect "one login: exit 0" $?
[ -z "$out" ]; expect "one login: silent" $?

# --- fj saying there are no logins counts as empty --------------------------------------
stub "$b" fj "No logins"
stub "$b" tea ""
run "$b" PREFLIGHT_PKG=brew
printf '%s' "$out" | grep -q 'neither fj nor tea holds a login'; expect "'No logins' text counts as empty" $?

# --- With vcs, fj and tea are not needed -----------------------------------------------
b=$(newbin vcsonly)
stub "$b" jq ""
stub "$b" vcs ""
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 0 ]; expect "vcs, no fj or tea: exit 0" $?
[ -z "$out" ]; expect "vcs, no fj or tea: silent" $?

# --- With vcs, an empty fj and tea login is no fault -----------------------------------
stub "$b" fj ""
stub "$b" tea ""
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 0 ]; expect "vcs, no login: exit 0" $?
[ -z "$out" ]; expect "vcs, no login: silent" $?

# --- With vcs, a missing jq is still a fault -------------------------------------------
b=$(newbin vcsnojq)
stub "$b" vcs ""
run "$b" PREFLIGHT_PKG=brew
[ "$rc" -eq 1 ]; expect "vcs, no jq: exit 1" $?
[ "$out" = "jq is not installed. Run: brew install jq" ]; expect "vcs, no jq: names jq only" $?

# --- The clone-address test rides here, because CI already runs this file ---------------
"$HERE/clone-address.test.sh"; expect "clone-address.test.sh passes" $?

echo "preflight.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
