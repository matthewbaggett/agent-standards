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

# The code-comment cases hold literal backticks in single quotes. Nothing there must expand.
# shellcheck disable=SC2016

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

# The code-comment scan skips code spans, fenced blocks, addresses, and @see targets (#142).
# Each case gets its own repo, with the shared vale.ini, so that its result is its own. The
# comment lines are the real lines from Someones.Computer that the issue names. Each one gave a
# finding that no rewrite could fix without a change to a fact.
# Not a pipe into the function: a pipe runs it in a subshell, which loses the pass and fail
# counts and the `cd`.
fixture="$work/fixture.php"

raw_case() { # name, expected exit code, expected text. The PHP file is $fixture.
  local name="$1" want="$2" text="$3"
  mkdir "$work/code-$name"
  cd "$work/code-$name"
  git init -q
  sed "s#^StylesPath = .*#StylesPath = $here/styles#" "$here/vale.ini" >.vale.ini
  mv "$fixture" fixture.php
  commit fixture
  check "code: $name" "$want" "$text" php "$lint" --all --code
}

code_case() { # name, expected exit code, expected text, comment line...
  local name="$1" want="$2" text="$3"
  shift 3
  {
    printf '<?php\n\nfinal class Fixture\n{\n    /**\n'
    printf '     * %s\n' "$@"
    printf '     */\n    public function run(): void\n    {\n    }\n}\n'
  } >"$fixture"
  raw_case "$name" "$want" "$text"
}

clean="no ASD-STE100 word or semicolon violations"

# Microsoft.AMPM read the "9AM" in a failure code, in a fenced block and in backticks.
code_case fenced-failure-code 0 "$clean" \
  '```bash' '# one failure by its F-code' 'app:failure:acknowledge F-9AMCVNQ9 --issue 1189' '```'
code_case backticked-failure-code 0 "$clean" \
  'Acknowledge `F-9AMCVNQ9` once the sweep files it.'
# Microsoft.Negative read the -1 in a git command.
code_case backticked-command 0 "$clean" \
  '  `git log -1 --format=%cI` tracks local commits and branch switches live.'
# Microsoft.FirstPerson read the .me in an email address, and in a URL.
code_case email-address 0 "$clean" \
  'Guarantee a platform admin account for matthew@baggett.me: create it if'
code_case url 0 "$clean" \
  'The page at https://baggett.me/me/about says so.'
# Microsoft.FirstPerson read the method name in a @see target. The real line also has an em
# dash. That is a real fault, so this copy has a comma in its place.
code_case see-inline 0 "$clean" \
  'on it, {@see \App\Controller\CliAccountController::me()}.'
code_case see-tag 0 "$clean" \
  '@see \App\Controller\CliAccountController::me()'
code_case link-inline 0 "$clean" \
  'Read {@link https://baggett.me/me} for the rest.'
# Microsoft.Vocab read "author" in two identifiers.
code_case backticked-identifiers 0 "$clean" \
  'card reads `author.tierPin` and `author.tierPinReason` to build a form'

# The mask is only for code. The prose around it still gets every rule.
code_case prose-beside-code 1 "passive voice" \
  'This sentence is flagged by us, next to `git log -1`.'
# A code span can go on to the next comment line. The dash after it is prose, so it blocks.
code_case span-over-two-lines 1 "Remove the spaces around" \
  'so a first deploy onto it does not fail with `network someones_ingress not' \
  'found` — the manual `app:ingress:install` step this used to require.'
# The second half of a span on two lines is code too. Here it holds the "9AM" of a failure code.
code_case span-second-half 0 "$clean" \
  'Run `app:failure:acknowledge' \
  'F-9AMCVNQ9` once the sweep files it.'
# Three backticks inside a sentence open no span, because no run of three closes them. So the
# dash on the next line is still prose.
code_case unmatched-run 1 "Remove the spaces around" \
  'client-side renderer, so a ```mermaid fence would reach the reader as a code' \
  'block. The alternative was vendoring Mermaid into `assets/vendor/` — 3.5 MB'
# A semicolon just after a URL is prose.
code_case url-then-semicolon 1 "semicolon" \
  'Every address built from the request became http://; the fix trusts the proxy.'
# A block comment ends a fence that has no closing line. The comment after it still gets read.
{
  printf '<?php\n\n/**\n * ```\n * app:failure:acknowledge F-9AMCVNQ9\n */\n'
  printf '// This line is flagged by us.\nfinal class Fixture\n{\n}\n'
} >"$fixture"
raw_case open-fence-ends-with-comment 1 "fixture.php:7:"
# Vale puts the span of a finding in a one-line docblock two columns too far left. The dash
# after a code span is still prose, so it must still block.
printf '<?php\n\nfinal class Fixture\n{\n    /** `postgres 17`, `mysql 8.0` — the entry. */\n    public string $name = %s;\n}\n' "''" >"$fixture"
raw_case one-line-docblock-dash 1 "Remove the spaces around"
printf '<?php\n\nfinal class Fixture\n{\n    /** No dots, and `@` is spelled `%s` here. */\n    public string $name = %s;\n}\n' "''" "''" >"$fixture"
raw_case one-line-docblock-passive 1 "passive voice"
# `vcs vale` has no grammar until `vale sync` fetches it. This fake `vcs` warns until a sync
# leaves its mark. FAKE_SYNC_FAILS makes each sync leave no mark. FAKE_SYNC_TIMEOUTS makes the
# first sync leave no mark, as a download that times out does.
mkdir "$work/fakevcs"
cat >"$work/fakevcs/vcs" <<'FAKE'
#!/bin/sh
case " $* " in
    *" --version "*) exit 0 ;;
    *" sync "*)
        if [ -n "${FAKE_SYNC_TIMEOUTS:-}" ] && [ ! -f "$FAKE_MARK.first" ]; then
            : >"$FAKE_MARK.first"
        elif [ -z "${FAKE_SYNC_FAILS:-}" ]; then
            : >"$FAKE_MARK"
        fi ;;
    *) [ -f "$FAKE_MARK" ] || echo 'W101 grammar "php" is not installed' >&2
       echo '{}' ;;
esac
FAKE
chmod +x "$work/fakevcs/vcs"
printf '<?php\n\n$a = 1;\n' >"$fixture"
FAKE_MARK="$work/mark-a" PATH="$work/fakevcs:$PATH" raw_case grammar-synced 0 "fetching the Vale grammars"
printf '<?php\n\n$a = 1;\n' >"$fixture"
FAKE_MARK="$work/mark-c" FAKE_SYNC_TIMEOUTS=1 PATH="$work/fakevcs:$PATH" raw_case grammar-retried 0 "$clean"
printf '<?php\n\n$a = 1;\n' >"$fixture"
FAKE_MARK="$work/mark-b" FAKE_SYNC_FAILS=1 PATH="$work/fakevcs:$PATH" raw_case grammar-still-missing 2 "still missing"

# An exact quote isn't masked, because its words are prose. It stays in the baseline. The quote
# row in the issue passes this way, and only this way.
code_case exact-quote 1 "passive voice" \
  'Locks the behaviour of the lint, per the done-when:' \
  '"a synthetic DROP COLUMN migration is flagged, an additive one is' \
  'not."'
check "code: write a baseline for the quote" 0 "wrote 1 finding(s)" \
  php "$lint" --all --code --write-baseline baseline.txt
check "code: a baselined exact quote passes" 0 "1 baselined finding(s) don't block" \
  php "$lint" --all --code --baseline baseline.txt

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

# --staged with the code-span filter (#142). The staged comment holds a semicolon inside a code
# span, so it gives no finding. The same words on disk have no backticks, so they would block.
# A pass shows that the filter reads the staged blob, not the working tree.
printf '<?php\n\n// Run `make a; make b` to build it.\necho 1;\n' >code.php
git add code.php
printf '<?php\n\n// Run make a; make b to build it.\necho 1;\n' >code.php
check "staged: a code span in a staged comment gives no finding" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main --staged --code
check "working tree: the same words with no span block" 1 "code.php:3:" php "$lint" --base main --code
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

# A merge commit. The branch merges main into itself, and main moved on after the fork. HEAD is
# still the branch tip, so its merge base with main is the old fork point. The lines that main
# added since then are in the merge, but they are not the work of the branch. They must not block.
mkdir "$work/merge"
cd "$work/merge"
git init -q -b main
printf 'StylesPath = %s/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf '# Notes\n\nNothing is wrong here.\n' >doc.md
commit fixture
git switch -q -c feature
printf '# Branch\n\nThe branch adds a clean file.\n' >branch.md
commit "branch work"
git switch -q main
printf '# Notes\n\nNothing is wrong here.\n\nMain adds an old fault; it has a semicolon.\n' >doc.md
printf '# Main\n\nMain adds a new file; it has a semicolon too.\n' >main.md
commit "main moves on"
git switch -q feature
git -c user.name=test -c user.email=test@example.com merge -q --no-commit --no-ff main >/dev/null 2>&1
check "merge: the lines of main do not block" 0 "1 file(s) checked" php "$lint" --base main --staged
check "merge: the working tree mode agrees" 0 "1 file(s) checked" php "$lint" --base main

# A fault that the branch stages during the merge still blocks.
printf '# Branch\n\nThe branch adds a clean file.\n\nA fix during the merge has a fault; it blocks.\n' >branch.md
git add branch.md
check "merge: a fault of the branch blocks" 1 "branch.md:5:" php "$lint" --base main --staged
git merge --abort

# With no merge in progress, the old fork point stays the base. The lines of main are not in
# the branch, so nothing blocks, and only the file of the branch is checked.
check "merge: no merge, the fork point is the base" 0 "1 file(s) checked" php "$lint" --base main --staged

# A conflict that the merge resolves. Both sides change the same line. The resolution writes a
# new line that neither parent has. A fault in it blocks. A clean resolution passes.
mkdir "$work/conflict"
cd "$work/conflict"
git init -q -b main
printf 'StylesPath = %s/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf '# Notes\n\nThe shared line says one thing.\n' >doc.md
commit fixture
git switch -q -c feature
printf '# Notes\n\nThe branch says its own thing.\n' >doc.md
commit "branch edit"
git switch -q main
printf '# Notes\n\nMain says its own thing.\n' >doc.md
commit "main edit"
git switch -q feature
git -c user.name=test -c user.email=test@example.com merge -q --no-commit --no-ff main >/dev/null 2>&1 || true
printf '# Notes\n\nThe resolution joins both; it has a semicolon.\n' >doc.md
git add doc.md
check "conflict: a fault in the resolution blocks" 1 "doc.md:3:" php "$lint" --base main --staged
printf '# Notes\n\nThe resolution joins both sides.\n' >doc.md
git add doc.md
check "conflict: a clean resolution passes" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --base main --staged
git merge --abort

# A .mjs and a .cjs file (#146). Vale 3.21.0 has no comment lexer for them, and a [formats]
# mapping to js makes Vale report nothing. So the script reads a temporary .js copy. Code lines
# give no finding. A comment fault still blocks, with the right line number.
mkdir "$work/esm"
cd "$work/esm"
git init -q -b main
printf 'StylesPath = %s/styles\n\n[*.{js,mjs,cjs}]\nBasedOnStyles = ASD-STE100\n' "$here" >.vale.ini
printf 'import fs from "fs";\nconst a = fs.read("x;y");\n' >tool.mjs
cp tool.mjs tool.cjs
commit fixture
git switch -q -c esm-change
printf '// A clean comment.\nimport fs from "fs";\nconst a = fs.read("x;y");\nexport const b = 1;\n' >tool.mjs
cp tool.mjs tool.cjs
commit "add a clean comment"
check "esm: code lines give no finding" 0 "2 file(s) checked" php "$lint" --base main --code
printf '// A new comment has a fault; it blocks.\nimport fs from "fs";\nconst a = fs.read("x;y");\nexport const b = 1;\n' >tool.mjs
check "esm: a comment fault blocks, on its own line" 1 "tool.mjs:1:" php "$lint" --base main --code
git add tool.mjs
check "esm: the staged blob is read too" 1 "tool.mjs:1:" php "$lint" --base main --staged --code
check "esm: --file reads a .cjs file by its comments" 0 "no ASD-STE100 word or semicolon violations" php "$lint" --file tool.cjs

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
