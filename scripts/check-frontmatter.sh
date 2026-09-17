#!/usr/bin/env bash
# Check YAML frontmatter on skills/*/SKILL.md and commands/*.md.
#
# A file with no frontmatter at all is not flagged — some SKILL.md files are internal
# helpers meant to be read as prose by another skill, not registered via the `/` menu (see
# README.md's "internal helpers" section), so having none is a valid choice. What this
# script catches is a frontmatter block that exists but is missing a field the file's own
# kind requires — that's always a mistake, not a choice.
#
# Usage: scripts/check-frontmatter.sh
# Exit 0 = every frontmatter block present is well-formed. 1 = at least one is missing a
# required field.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0

check_file() {
  local file="$1"
  shift
  local required=("$@")

  [ "$(head -n1 "$file")" = "---" ] || return 0

  local block
  block="$(sed -n '2,/^---$/p' "$file" | sed '$d')"

  for key in "${required[@]}"; do
    if ! grep -qE "^${key}:[[:space:]]*\S" <<<"$block"; then
      echo "MISSING '${key}:' in frontmatter — $file"
      fail=1
    fi
  done
}

for f in skills/*/SKILL.md; do
  check_file "$f" name description
done

for f in commands/*.md; do
  check_file "$f" description
done

if [ "$fail" -eq 0 ]; then
  echo "check-frontmatter: all present frontmatter blocks are well-formed."
fi

exit "$fail"
