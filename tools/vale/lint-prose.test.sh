#!/usr/bin/env bash
# Test table for tools/vale/lint-prose.sh and the full-hash skip in tools/vale/vale.ini.
#
# A park line for a pull request names the full 40-character head hash. Readability counted that
# hash as one very long word, so a clean comment failed (#2599 in someones.computer). The shared
# `TokenIgnores` pattern removes a full hash from the text that the document-level rules read.
#
# Each case runs in a new, temporary git repo. The repo's own .vale.ini points at this
# checkout's styles by an absolute path.
#
# Usage: tools/vale/lint-prose.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lint="$here/lint-prose.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

check() { # name, expected exit code, expected text in the output, command...
  local name="$1" want="$2" text="$3"
  shift 3
  local out got=0
  out="$("$@" 2>&1)" || got=$?
  if [ "$got" = "$want" ] && grep -qF -- "$text" <<<"$out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s: exit %s (want %s), output:\n%s\n' "$name" "$got" "$want" "$out"
  fi
}

cd "$work"
git init -q
# Take the real file and point its StylesPath at this checkout.
sed "s#^StylesPath = .*#StylesPath = $here/styles#" "$here/vale.ini" >.vale.ini

hash=0123456789abcdef0123456789abcdef01234567

check "short comment with a full hash" 0 "clean" "$lint" "Park at $hash now."
check "long sentence with a full hash" 0 "clean" "$lint" "The branch head is $hash and the checks are green."
check "short hash" 0 "clean" "$lint" "Park at abcdef0 now."

# The skip must not hide a real fault in the text around the hash.
check "fault beside a hash still blocks" 1 "semicolon" "$lint" "Park at $hash now; it waits."
# A hex string of any other length is not a full hash.
check "41-character hex string still blocks" 1 "finding(s)" "$lint" "Park at ${hash}0 now."

# A finding ends with a fix hint for its kind, so the writer knows the next edit.
check "hint block opens" 1 "To fix:" "$lint" "We ship it."
check "hint for first person" 1 "Person: name the actor" "$lint" "We ship it."
check "hint for passive voice" 1 "Passive voice: say who does the action" "$lint" "The disk is mounted by the host."
check "hint for a word to avoid" 1 "Word choice: swap each flagged word" "$lint" "Utilize the disk."
check "hint for a semicolon" 1 "Semicolon: end the sentence there" "$lint" "Park it; wait."
check "hint points at the primer" 1 "docs/Topics/Prose-Primer.md" "$lint" "We ship it."
# A clean text gets no hint block.
if "$lint" "The host mounts the disk." 2>&1 | grep -qF "To fix:"; then
    fail=$((fail + 1))
    printf 'FAIL a clean text printed a hint block\n'
else
    pass=$((pass + 1))
fi

printf '%s pass, %s fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
