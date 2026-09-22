#!/usr/bin/env bash
# Check that no commit in a range carries an AI-attribution trailer.
#
# VCS.md's ground rules: "No AI attribution in commit messages. Do not add
# `Co-Authored-By: Claude`, 'Generated with Claude Code', or any similar trailer or line.
# Commit messages describe the change, nothing else." This is the mechanical half of that
# rule — it can't judge whether a message describes the change, only that no forbidden
# trailer made it in.
#
# Usage: scripts/check-commit-attribution.sh [<base>] [<head>]
#   <base> defaults to origin/main, <head> defaults to HEAD.
# Exit 0 = no offending commit in range. 1 = at least one found.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# shellcheck source=lib-attribution-pattern.sh disable=SC1091
source scripts/lib-attribution-pattern.sh

base="${1:-origin/main}"
head="${2:-HEAD}"

fail=0

while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  hit="$(git log -1 --format='%B' "$sha" | grep -inE "$ATTRIBUTION_PATTERN" || true)"
  if [ -n "$hit" ]; then
    echo "FORBIDDEN ATTRIBUTION TRAILER in $sha:"
    echo "  ${hit//$'\n'/$'\n'  }"
    fail=1
  fi
done < <(git log --format='%H' "${base}..${head}")

if [ "$fail" -eq 0 ]; then
  echo "check-commit-attribution: no AI-attribution trailer in ${base}..${head}."
fi

exit "$fail"
