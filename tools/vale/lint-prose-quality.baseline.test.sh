#!/usr/bin/env bash
# Test table for the --baseline and --write-baseline options of tools/vale/lint-prose-quality.php.
#
# Each case runs in a new, temporary git repo with one Markdown file. The fixtures are not
# tracked files in agent-standards, because the prose lint of this repo would then find them.
# The repo's own .vale.ini points at this checkout's styles by an absolute path.
#
# Usage: tools/vale/lint-prose-quality.baseline.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# A git hook or a worktree session can set these. They would point the temporary repo at the
# wrong place.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lint="$here/lint-prose-quality.php"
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
printf 'StylesPath = %s/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf '# Notes\n\nThe old line keeps its fault; it has a semicolon.\n' >doc.md
git add -A
git -c user.name=test -c user.email=test@example.com commit -qm fixture

check "write" 0 "wrote 1 finding(s)" php "$lint" --all --write-baseline baseline.txt
check "old finding passes" 0 "1 baselined finding(s) don't block" php "$lint" --all --baseline baseline.txt

# The same finding moves down a line. The key has no line number, so it still passes.
printf '# Notes\n\nA new first line.\n\nThe old line keeps its fault; it has a semicolon.\n' >doc.md
check "moved finding passes" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --all --baseline baseline.txt

printf '\nA new line brings a new fault; it blocks.\n' >>doc.md
check "new finding blocks" 1 "doc.md:7:" php "$lint" --all --baseline baseline.txt

printf '# Notes\n\nNothing is wrong here.\n' >doc.md
check "fixed finding reports gone" 0 "1 baseline entry is no longer found" php "$lint" --all --baseline baseline.txt

check "missing file" 2 "does not exist" php "$lint" --all --baseline no-such-file.txt

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
