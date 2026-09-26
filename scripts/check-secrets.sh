#!/usr/bin/env bash
# Scan the full git history for secrets with gitleaks, and fail when the scan did not run.
#
# gitleaks exits 0 when it can't read the history. It logs `[git] fatal: not a git
# repository` and `0 commits scanned`, and the job goes green with nothing checked. This
# script turns each of those states into a failure.
#
# Usage: scripts/check-secrets.sh
#   Needs `gitleaks` on PATH, and a full clone (not shallow).
# Exit 0 = the scan read at least one commit and found no leak. 1 = anything else.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "check-secrets: $(pwd) is not a git repository."
  exit 1
fi

if [ "$(git rev-parse --is-shallow-repository)" != "false" ]; then
  echo "check-secrets: the clone is shallow. Check out with fetch-depth: 0."
  exit 1
fi

gitleaks version

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

status=0
gitleaks git --redact --verbose --no-color . 2>&1 | tee "$log" || status=$?

if [ "$status" -ne 0 ]; then
  echo "check-secrets: gitleaks exited ${status}."
  exit 1
fi

if grep -qE '\[git\]|fatal:' "$log"; then
  echo "check-secrets: gitleaks reported a git error. The scan is not complete."
  exit 1
fi

scanned="$(sed -nE 's/.* ([0-9]+) commits scanned.*/\1/p' "$log" | tail -n 1)"
if [ -z "$scanned" ] || [ "$scanned" -eq 0 ]; then
  echo "check-secrets: gitleaks scanned ${scanned:-no} commits. Expected more than 0."
  exit 1
fi

echo "check-secrets: ${scanned} commits scanned, no leak found."
