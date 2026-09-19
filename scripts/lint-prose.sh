#!/usr/bin/env bash
# Lints prose for language complexity: jargon, passive voice, weasel words, run-on sentences,
# readability grade, and insensitive language. Wraps Vale + alex via `docker run`, per
# docs/Topics/Tooling.md — no local installs, nothing left on the host.
#
# Usage:
#   scripts/lint-prose.sh [path ...]      # lint files/directories (default: the doc set below)
#   printf '%s' "$text" | scripts/lint-prose.sh --stdin
#
# See docs/Topics/Language-Complexity.md for the rule set and thresholds.
set -euo pipefail

VALE_IMAGE="${VALE_IMAGE:-jdkato/vale:latest}"
ALEX_IMAGE="${ALEX_IMAGE:-node:20-alpine}"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

docker_vale() {
  docker run --rm -i -v "$repo_root":/work -w /work "$VALE_IMAGE" "$@"
}

sync_vale_styles() {
  docker_vale sync >/dev/null 2>&1 || true
}

status=0

if [[ "${1:-}" == "--stdin" ]]; then
  input="$(cat)"

  echo "== Vale (jargon, passive voice, weasel words, sentence length, readability) =="
  sync_vale_styles
  printf '%s' "$input" | docker_vale --config=.vale.ini --ext=.md || status=$?

  echo
  echo "== alex (insensitive/inconsiderate language) =="
  printf '%s' "$input" | docker run --rm -i -v "$repo_root":/work -w /work "$ALEX_IMAGE" \
    npx --yes alex --stdin || status=$?

  exit "$status"
fi

targets=("$@")
if [[ "${#targets[@]}" -eq 0 ]]; then
  targets=(docs CLAUDE.md README.md commands languages frameworks)
fi

echo "== Vale (jargon, passive voice, weasel words, sentence length, readability) =="
sync_vale_styles
docker_vale --config=.vale.ini "${targets[@]}" || status=$?

echo
echo "== alex (insensitive/inconsiderate language) =="
docker run --rm -v "$repo_root":/work -w /work "$ALEX_IMAGE" \
  npx --yes alex "${targets[@]}" || status=$?

exit "$status"
