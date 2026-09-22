#!/usr/bin/env bash
# Check that the prose linter finds the same files in both directory layouts, and that its two
# scope paths agree with each other.
#
# tools/vale/lint-prose-quality.php decides scope twice, in two separate code paths:
#
#   inScope()          the diff-mode gate. A path test. It reads no filesystem.
#   everyInScopeFile() the --all collector. It walks the working tree.
#
# A path that --all collects must also pass inScope(). When the two disagree, one mode drops
# files and still exits 0. That reads as coverage and gives none. Issue #89 in
# Grey.ooo/FilingCabinet shows what that looks like in the field. That project keeps its skills
# and commands under .claude/. Both modes missed every one of them. A prose-only change then
# reported no files checked, and it passed.
#
# This script builds one throwaway git repo for each layout. The two repos hold the same
# content. It then compares three counts:
#
#   1. --all in the root layout, compared with the fixture's own file count
#   2. --all in the .claude/ layout, compared with the same count
#   3. diff mode over a commit that adds every one of those files, compared with the same count
#
# Count 3 is the invariant. Diff mode reaches a file only through inScope(). --all reaches a
# file only through everyInScopeFile(). Equal counts mean both paths saw the same set.
#
# Symlinked content is the one deliberate exception to that invariant. --all leaves it out, and
# a diff never names a path below a symlink, so the two modes agree there too. See
# isSymlinkedIn() in the linter. The fixtures hold no symlink, so this check reads the plain
# case.
#
# Each fixture also holds two decoys. One is a file in a skill directory that isn't a
# SKILL.md. The other is a file in a commands directory that isn't Markdown. A change that
# collects too much fails this check as well.
#
# This script checks scope. It doesn't check prose. It ignores the linter's own exit code on
# purpose. The fixture text is throwaway, and Vale's opinion of it isn't the subject here.
# This script reads only the count of files checked.
#
# Usage: scripts/check-prose-scope.sh
# Exit 0 = both layouts agree, and both scope paths agree. 1 = they don't. 2 = can't check.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
repo_root="$PWD"

if ! command -v vale > /dev/null 2>&1; then
  echo "check-prose-scope: vale is not installed (mise install) — cannot check" >&2
  exit 2
fi
if ! command -v php > /dev/null 2>&1; then
  echo "check-prose-scope: php is not installed — cannot check" >&2
  exit 2
fi

# Six files are in scope. Two more are decoys that must stay out of it.
expected=6

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

# Builds one fixture repo. $1 is the directory. $2 is the prefix the skills and commands
# directories sit under: empty for the repo root, ".claude/" for the other layout.
build_fixture() {
  local dir="$1" prefix="$2"

  mkdir -p "$dir/docs/Topics" "$dir/${prefix}skills/alpha" "$dir/${prefix}skills/beta" \
    "$dir/${prefix}commands/nested"

  # The base commit holds only .vale.ini, which is out of scope. Every in-scope file below
  # then arrives in the second commit, so diff mode over HEAD~1 sees every one of them.
  printf 'StylesPath = %s\n\n[*.md]\nBasedOnStyles = ASD-STE100\n' \
    "$repo_root/tools/vale/styles" > "$dir/.vale.ini"

  (
    cd "$dir"
    git init -q
    git add -A
    git -c user.email=scope@check -c user.name=scope commit -qm "Fixture base"
  )

  for path in CLAUDE.md README.md docs/Topics/Thing.md \
    "${prefix}skills/alpha/SKILL.md" \
    "${prefix}commands/one.md" \
    "${prefix}commands/nested/two.md"; do
    printf 'Test fixture prose.\n' > "$dir/$path"
  done

  # Decoys. Neither is in scope. A change that collects either one fails the count.
  printf 'Test fixture prose.\n' > "$dir/${prefix}skills/beta/NOTES.md"
  printf 'Test fixture prose.\n' > "$dir/${prefix}commands/three.txt"

  (
    cd "$dir"
    git add -A
    git -c user.email=scope@check -c user.name=scope commit -qm "Add every in-scope file"
  )
}

# Runs the linter in $dir and prints the "N file(s) checked" count it reports.
count_checked() {
  local dir="$1"
  shift
  (cd "$dir" && php "$repo_root/tools/vale/lint-prose-quality.php" "$@" 2>&1 || true) \
    | grep -oE '[0-9]+ file\(s\) checked' | grep -oE '^[0-9]+' | head -1
}

fail=0

check() {
  local label="$1" got="$2"
  if [ "$got" = "$expected" ]; then
    printf '  ok    %-44s %s file(s)\n' "$label" "$got"
  else
    printf '  FAIL  %-44s %s file(s), expected %s\n' "$label" "${got:-none}" "$expected"
    fail=1
  fi
}

for layout in root claude; do
  case "$layout" in
    root) prefix="" ;;
    claude) prefix=".claude/" ;;
  esac

  dir="$workdir/$layout"
  mkdir -p "$dir"
  build_fixture "$dir" "$prefix"

  check "$layout layout, --all (everyInScopeFile)" "$(count_checked "$dir" --all)"
  check "$layout layout, diff mode (inScope)" "$(count_checked "$dir" --base HEAD~1)"
done

if [ "$fail" -eq 0 ]; then
  echo "check-prose-scope: both layouts reach every in-scope file, in --all and in diff mode."
fi

exit "$fail"
