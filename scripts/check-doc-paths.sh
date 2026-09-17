#!/usr/bin/env bash
# Check that relative paths referenced from Markdown docs actually resolve.
#
# This is a cheap, mechanical stand-in for part of what /audit-docs does by hand — it
# catches a renamed or deleted file a doc still points at. It does not replace /audit-docs:
# it only checks that a path *exists*, not that the prose describing it is still accurate.
#
# Scope: CLAUDE.md, README.md, docs/**/*.md — the same set /audit-docs itself audits.
# skills/*/SKILL.md and commands/*.md are deliberately excluded: several skills document
# illustrative worked examples (fake Forgejo URLs, a hypothetical consuming project's file
# paths) that look like broken links to a script but aren't meant to resolve here.
#
# What counts as a checkable path: a Markdown link target — [text](target) — that is
# relative (no scheme, doesn't start with #). A `#fragment` suffix on it is stripped before
# checking (fragment validity is markdownlint's MD051 job, not this script's). An absolute
# URL (http://, https://, mailto:) or a bare in-page anchor (#foo) is skipped.
#
# Usage: scripts/check-doc-paths.sh
# Exit 0 = every relative link target resolves. 1 = at least one is broken.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0

files=(CLAUDE.md README.md)
while IFS= read -r -d '' f; do files+=("$f"); done < <(find docs -name '*.md' -print0 2>/dev/null)

for file in "${files[@]}"; do
  [ -f "$file" ] || continue
  dir="$(dirname "$file")"

  while IFS= read -r target; do
    [ -n "$target" ] || continue
    case "$target" in
      http://* | https://* | mailto:* | '#'*) continue ;;
    esac
    target="${target%%#*}"
    [ -n "$target" ] || continue

    resolved="$dir/$target"
    if [ ! -e "$resolved" ] && [ ! -e "$target" ]; then
      echo "BROKEN PATH '$target' — $file"
      fail=1
    fi
  done < <(grep -oE '\]\([^)]+\)' "$file" | sed -E 's/^\]\((.*)\)$/\1/')
done

if [ "$fail" -eq 0 ]; then
  echo "check-doc-paths: every relative link target resolves."
fi

exit "$fail"
