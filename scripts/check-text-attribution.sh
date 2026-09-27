#!/usr/bin/env bash
# Check arbitrary text (a PR body, a comment) for an AI-attribution trailer.
#
# check-commit-attribution.sh covers the case a commit adds one. This script covers text a
# commit never touches: a PR description, or a Forgejo comment, that carries the same trailer —
# pasted in by hand, or by a skill that didn't strip it. lint-tracker-prose.yml calls this on
# the same PR/comment body it already extracts for the ASD-STE100 check, and shares its
# self-authored-comment skip so this can't fall into the same self-flagging loop that check
# exists to prevent.
#
# Usage: scripts/check-text-attribution.sh <file>
# Exit 0 = clean. Exit 1 = at least one trailer found.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# shellcheck source=lib-attribution-pattern.sh disable=SC1091
source scripts/lib-attribution-pattern.sh

file="${1:?usage: check-text-attribution.sh <file>}"

hit="$(grep -inE "$ATTRIBUTION_PATTERN" "$file" || true)"

if [ -n "$hit" ]; then
  echo "FORBIDDEN ATTRIBUTION TRAILER:"
  echo "  ${hit//$'\n'/$'\n'  }"
  exit 1
fi

echo "check-text-attribution: no AI-attribution trailer in $file."
