#!/usr/bin/env bash
# Classify a diff's file list as docs-only or not, per VCS.md's rule.
#
# "Docs-only means *.md, *.markdown and docs/**, and nothing else. config/, templates/,
# .github/, a Makefile, a lockfile are all code. A workflow file never qualifies however
# docs-like it looks, and neither does .markdownlint.yaml or bin/lint-markdown.sh — changing
# how the docs are linted is a pipeline change." — VCS.md#skipping-automated-checks-on-docs-only-changes
#
# In this repo that also means: hooks/**, tools/**, scripts/**, and .markdownlint-cli2.jsonc
# are code, even though most of what they touch is prose — they are the tooling that checks
# or ships the docs, not the docs themselves. `false` wins every doubt, per the same section.
#
# Usage: git diff --name-only <base>...<head> | scripts/docs-only-change.sh
#        scripts/docs-only-change.sh <base> [<head>]     # reads the diff itself
# Prints "true" or "false" and exits 0 either way — this classifies, it doesn't gate.

set -euo pipefail

if [ -t 0 ] || [ "$#" -gt 0 ]; then
  cd "$(dirname "${BASH_SOURCE[0]}")/.."
  base="${1:-origin/main}"
  head="${2:-HEAD}"
  files="$(git diff --name-only "${base}...${head}")"
else
  files="$(cat)"
fi

if [ -z "$files" ]; then
  echo "true"
  exit 0
fi

while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in
    *.md | *.markdown | docs/*) continue ;;
    *)
      echo "false"
      exit 0
      ;;
  esac
done <<<"$files"

echo "true"
