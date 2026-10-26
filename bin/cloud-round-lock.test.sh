#!/usr/bin/env bash
# Test for bin/cloud-round-lock.sh. Run it from anywhere:  bin/cloud-round-lock.test.sh
set -uo pipefail

S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/cloud-round-lock.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
D="$TMP/state"
pass=0
fail=0

check() { # <name> <got> <want>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"
  fi
}
run() { out="$("$S" "$@" 2>"$TMP/err")"; rc=$?; err="$(cat "$TMP/err")"; }

run show "$D"
check "no lock is free" "$out" free
run take "$D" a
check "take makes the folder" "$rc $(test -d "$D" && echo dir)" "0 dir"
check "lock names a" "$(cut -f1 "$D/lock")" a
run take "$D" b
check "a second round is refused" "$rc" 1
check "says who holds it" "$(cut -d' ' -f1-4 <<<"$out")" "cloud-round-lock: held by a"
run take "$D" a
check "the holder can take it again" "$rc" 0
run drop "$D" b
check "drop by another id keeps the lock" "$(cut -f1 "$D/lock")" a
run drop "$D" a
check "drop by the holder frees it" "$rc $(test -e "$D/lock" && echo kept || echo gone)" "0 gone"
run drop "$D" a
check "drop with no lock is fine" "$rc" 0

printf 'old\t%s\n' "$(($(date +%s) - 4000))" >"$D/lock"
run take "$D" c
check "a stale lock is taken over" "$rc $(cut -f1 "$D/lock")" "0 c"
check "says so on stderr" "$(cut -d' ' -f1-8 <<<"$err")" "cloud-round-lock: took over a stale lock of old,"
printf 'old\t%s\n' "$(($(date +%s) - 100))" >"$D/lock"
CLOUD_ROUND_LOCK_MAX=50 run take "$D" c
check "the limit comes from the env" "$rc" 0
printf 'junk\n' >"$D/lock"
run take "$D" d
check "a lock with no time is stale" "$rc" 0
"$S" drop "$D" d
CLAUDE_CODE_SESSION_ID=sess run take "$D"
check "the id defaults to the session" "$(cut -f1 "$D/lock")" sess
run show "$D"
check "show prints the holder" "$(cut -f1 <<<"$out")" sess

for args in "" "take" "nope $D"; do
  # shellcheck disable=SC2086
  "$S" $args >/dev/null 2>&1
  check "usage: [$args]" "$?" 64
done
CLAUDE_CODE_SESSION_ID='' "$S" take "$D" >/dev/null 2>&1
check "take with no id" "$?" 64
CLOUD_ROUND_LOCK_MAX=x "$S" show "$D" >/dev/null 2>&1
check "a bad limit" "$?" 64

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
