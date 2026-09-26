#!/usr/bin/env bash
# Check that relative paths referenced from Markdown docs actually resolve.
#
# This is a cheap, mechanical stand-in for part of what /audit-docs does by hand — it
# catches a renamed or deleted file a doc still points at. It does not replace /audit-docs:
# it only checks that a path *exists*, not that the prose describing it is still accurate.
#
# Scope: every Markdown file git lists (tracked, plus untracked files .gitignore doesn't
# exclude), the same scope as bin/lint-prose-quality.php. A symlink is skipped: the repo it
# points into checks it. An earlier version checked only CLAUDE.md, README.md, and
# docs/**/*.md, and missed a broken link in frameworks/symfony/docs/Bootstrap-Checklist.md.
#
# Skills hold worked examples with links that aren't meant to resolve here. Two rules keep
# them out without a path exclusion:
#   - Links inside a fenced code block or an inline `code span` are skipped. That's code
#     shown as an example, not a link.
#   - A target that starts with `…` or `...` is a placeholder (`[#12](…/issues/12)`), and is
#     skipped.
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

# Print each link target in $1, one per line, after dropping fenced code blocks and inline
# code spans. The backticks are literal Markdown marks, not a command substitution.
# shellcheck disable=SC2016
link_targets() {
  awk '/^[[:space:]]*(```|~~~)/ { fence = !fence; next } !fence' "$1" |
    sed -E 's/`[^`]*`//g' |
    grep -oE '\]\([^)]+\)' |
    sed -E 's/^\]\((.*)\)$/\1/'
}

files=()
while IFS= read -r -d '' f; do
  [ -L "$f" ] || files+=("$f")
done < <(git ls-files -z --cached --others --exclude-standard -- '*.md')

for file in "${files[@]}"; do
  [ -f "$file" ] || continue
  dir="$(dirname "$file")"

  while IFS= read -r target; do
    [ -n "$target" ] || continue
    case "$target" in
      http://* | https://* | mailto:* | '#'* | '…'* | '...'*) continue ;;
    esac
    target="${target%%#*}"
    [ -n "$target" ] || continue

    resolved="$dir/$target"
    if [ ! -e "$resolved" ] && [ ! -e "$target" ]; then
      echo "BROKEN PATH '$target' — $file"
      fail=1
    fi
  done < <(link_targets "$file")
done

if [ "$fail" -eq 0 ]; then
  echo "check-doc-paths: every relative link target resolves."
fi

exit "$fail"
