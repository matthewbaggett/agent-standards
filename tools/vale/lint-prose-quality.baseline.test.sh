#!/usr/bin/env bash
# Test table for the --baseline and --write-baseline options of tools/vale/lint-prose-quality.php,
# and for the diff mode with --code.
#
# Each case runs in a new, temporary git repo with one Markdown file or one PHP file. The fixtures are not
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

# The diff mode with --code, as the PR prose check runs it. It reads only the comment lines
# that a change adds. An old comment fault must not block a change that does not touch it.
commit() {
  git add -A
  git -c user.name=test -c user.email=test@example.com commit -qm "$1"
}

mkdir "$work/diff"
cd "$work/diff"
git init -q -b main
printf 'StylesPath = %s/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100\n\n[*.php]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf '<?php\n\n// The old comment keeps its fault; it has a semicolon.\necho 1;\n' >code.php
commit fixture

git switch -q -c code-only
printf '<?php\n\n// The old comment keeps its fault; it has a semicolon.\necho 2;\n' >code.php
commit "change code only"
check "diff: a code change passes" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main --code

git switch -q -c new-comment main
printf '<?php\n\n// The old comment keeps its fault; it has a semicolon.\necho 1;\n\n// A new comment brings a new fault; it blocks.\necho 2;\n' >code.php
commit "add a comment"
check "diff: a new comment fault blocks" 1 "code.php:6:" php "$lint" --base main --code
check "diff: no --code, no comments read" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main

# The diff mode with --staged, as a pre-commit hook runs it. HEAD doesn't hold the commit yet,
# and a hook that doesn't stash leaves unstaged edits on disk. So the check must read the index.
mkdir "$work/staged"
cd "$work/staged"
git init -q -b main
printf 'StylesPath = %s/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100\n\n[*.php]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf '# Notes\n\nNothing is wrong here.\n' >doc.md
commit fixture
git switch -q -c first-commit

# A new file, staged, and no commit on the branch yet.
printf '# New\n\nA staged new file has a fault; it blocks.\n' >new.md
git add new.md
check "staged: a new file blocks before its first commit" 1 "new.md:3:" php "$lint" --base main --staged

# A partly staged file. The staged line has a fault. An unstaged edit on top removes it.
printf '# Notes\n\nNothing is wrong here.\n\nThe staged line has a fault; it blocks.\n' >doc.md
git add doc.md
printf '# Notes\n\nNothing is wrong here.\n\nThe unstaged line is clean.\n' >doc.md
check "staged: a staged fault blocks under a clean unstaged edit" 1 "doc.md:5:" php "$lint" --base main --staged
check "staged: the report shows the staged text" 1 "The staged line has a fault" php "$lint" --base main --staged
git restore --staged new.md
rm new.md
check "working tree: without --staged, the staged fault is missed" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main

# The reverse. The staged line is clean, and the fault is only on disk. The commit leaves it out.
printf '# Notes\n\nNothing is wrong here.\n\nThe staged line is clean.\n' >doc.md
git add doc.md
printf '# Notes\n\nNothing is wrong here.\n\nThe unstaged line has a fault; it is not in the commit.\n' >doc.md
check "staged: an unstaged fault does not block" 0 "1 file(s) checked" php "$lint" --base main --staged
git checkout -q -- doc.md

# A new file that nobody staged isn't in the commit.
printf '# Loose\n\nAn untracked file has a fault; it is not in the commit.\n' >loose.md
check "staged: an untracked file does not block" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main --staged
rm loose.md

# --code reads the comments of the staged blob. The copy keeps the .php extension.
printf '<?php\n\n// A staged comment has a fault; it blocks.\necho 1;\n' >code.php
git add code.php
printf '<?php\n\n// The unstaged comment is clean.\necho 1;\n' >code.php
check "staged: --code reads the staged comment" 1 "code.php:3:" php "$lint" --base main --staged --code
check "staged: no --code, no comments read" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main --staged
git restore --staged code.php
rm code.php

# The baseline keys on the line text. With --staged, that text comes from the staged blob.
printf '# Notes\n\nNothing is wrong here.\n\nThe old line keeps its fault; it has a semicolon.\n' >doc.md
git add doc.md
php "$lint" --base main --staged --write-baseline "$work/staged-baseline.txt" >/dev/null 2>&1
printf '# Notes\n\nNothing is wrong here.\n\nThe unstaged text differs; so its key would too.\n' >doc.md
check "staged: the baseline matches the staged text" 0 "1 baselined finding(s) don't block" php "$lint" --base main --staged --baseline "$work/staged-baseline.txt"
git checkout -q -- doc.md

check "staged: refused with --all" 2 "--staged works only with the diff mode" php "$lint" --all --staged

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
