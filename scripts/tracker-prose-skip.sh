#!/usr/bin/env bash
# Decide whether lint-tracker-prose.yml lints a comment, from the event payload.
#
# It prints one word:
#
#   flag   The comment holds the flag marker. This workflow wrote it, so a lint would flag the
#          flag, forever (this happened live on PR #95).
#   claim  The comment's first line starts with the claim prefix from docs/Topics/VCS.md
#          ("⏳ claim "). A claim line is four key=value fields, not a sentence, so it fails the
#          readability check every time (issue #138).
#   lint   Anything else. Lint it.
#
# The claim match is the exact prefix at the start of the first line. A comment that only
# mentions a claim, or quotes one further down, is still linted.
#
# Usage: scripts/tracker-prose-skip.sh <event.json>

set -euo pipefail

event="${1:?usage: tracker-prose-skip.sh <event.json>}"

body=$(jq -r '.comment.body // ""' "$event")

case "$body" in
  *"<!-- lint-tracker-prose:"*)
    echo flag
    ;;
  "⏳ claim "*)
    echo claim
    ;;
  *)
    echo lint
    ;;
esac
