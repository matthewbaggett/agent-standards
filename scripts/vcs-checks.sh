#!/usr/bin/env bash
# The project check that `vcs git commit` runs. The binary calls this script with the phase as its
# first argument: commit, push, merge, or rebase. See docs/Topics/Vcs-Binary.md.
#
# The commit phase lints the staged Markdown, as the old vcs-commit.sh did. It runs
# lint-prose-quality.php with --base HEAD --staged, so it reads the index, with the same rules as
# CI. A project with no .vale.ini has not adopted the lint, so the phase does nothing. A project
# with .vale.ini and no lint script, or no php, fails with exit 69. It never passes in silence.
# The other phases do nothing.
#
# Exit: 0 ok, 1 the staged Markdown has prose findings, 69 the lint or php is missing.
set -euo pipefail

phase="${1:-}"
[ "$phase" = "commit" ] || exit 0

root="$(git rev-parse --show-toplevel)"
[ -f "$root/.vale.ini" ] || exit 0
[ -n "$(git -C "$root" diff --cached --name-only --diff-filter=ACM -- '*.md' 2>/dev/null)" ] || exit 0

lint=""
for candidate in \
  "$root/bin/lint-prose-quality.php" \
  "$root/.claude/agent-standards/tools/vale/lint-prose-quality.php"; do
  if [ -f "$candidate" ]; then
    lint="$candidate"
    break
  fi
done
if [ -z "$lint" ]; then
  echo "vcs-checks.sh: a staged Markdown file needs the prose lint, and lint-prose-quality.php is missing." >&2
  echo "Run: git submodule update --init --recursive. Then run the commit again." >&2
  exit 69
fi
if ! command -v php >/dev/null 2>&1; then
  echo "vcs-checks.sh: a staged Markdown file needs the prose lint, and php is not installed." >&2
  exit 69
fi

# HEAD does not exist in a repo with no commit. The empty tree stands in for it.
base="$(git -C "$root" rev-parse --verify -q HEAD || git -C "$root" hash-object -t tree /dev/null)"
(cd "$root" && php "$lint" --base "$base" --staged)
