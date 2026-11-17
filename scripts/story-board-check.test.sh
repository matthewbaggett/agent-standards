#!/usr/bin/env bash
# Test for skills/issue-triage/story-board-check.js. It runs the JS test under Node.
# Run it from anywhere:  scripts/story-board-check.test.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
command -v node >/dev/null 2>&1 || { echo "MISSING TOOL: node" >&2; exit 2; }
node scripts/story-board-check.test.js
