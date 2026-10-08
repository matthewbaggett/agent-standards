#!/usr/bin/env bash
# Test table for scripts/task-diagnose.sh. Each case gives a kind and an exit code, and checks
# a word of the line that the script prints on stderr. The script must print nothing for exit 0,
# and it must always exit 0 itself.
#
# Usage: scripts/task-diagnose.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/task-diagnose.sh"

pass=0
fail=0

ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# case_ <name> <kind> <code> <expected word, or empty for no output> [script name]
case_() {
  local name="$1" kind="$2" code="$3" want="$4" sname="${5:-}" out rc=0
  out="$("$script" "$kind" "$code" "$sname" 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then bad "$name" "script exited $rc, not 0"; return; fi
  if [ -z "$want" ]; then
    if [ -z "$out" ]; then ok "$name"; else bad "$name" "expected no output, got: $out"; fi
    return
  fi
  case "$out" in
    *"$want"*) ok "$name" ;;
    *) bad "$name" "expected '$want' in: $out" ;;
  esac
}

case_ "exit 0 prints nothing" forge 0 ""
case_ "forge 1 names a failed call" forge 1 "call failed" pr-status
case_ "forge 64 names a usage error" forge 64 "usage error" pr
case_ "forge 65 says nothing was sent" forge 65 "Nothing was sent" pr
case_ "forge 69 names the missing tool" forge 69 "no usable tool" issue
case_ "forge 70 names an unsupported command" forge 70 "doesn't offer"
case_ "forge 77 names the refused token" forge 77 "refused the token" protection
case_ "the line names the script" forge 65 "forge pr exited 65" pr
case_ "watch 1 names a failed check" watch 1 "check failed"
case_ "watch 2 names a conflict" watch 2 "conflicts"
case_ "watch 3 names a closed pull request" watch 3 "closed or merged"
case_ "watch 4 names a timeout" watch 4 "timed out"
case_ "lint 1 names a finding" lint 1 "found a problem"
case_ "lint 2 says it could not run" lint 2 "could not run"
case_ "forge 127 names a missing script" forge 127 "no script has that name" nope
case_ "201 says Task hid the code" forge 201 "Task hid the real code"
case_ "an unknown code is named" forge 99 "doesn't know"
case_ "a bad code prints the usage" forge abc "usage"
case_ "a missing code prints the usage" forge "" "usage"

echo
echo "task-diagnose.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
