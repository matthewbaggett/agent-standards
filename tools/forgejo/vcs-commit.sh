#!/usr/bin/env bash
# The checked replacement for a bare `git commit`. It works with a Forgejo remote and with a
# GitHub remote.
#
# Usage: vcs-commit.sh [-C <dir>] <git commit arguments>...
#
# First the script lints the staged Markdown, when the project has .vale.ini. It runs
# lint-prose-quality.php with --base HEAD --staged, so it reads the index, with the same rules
# as CI. A finding stops the commit with exit 65. A missing lint script or missing php stops it
# with exit 69.
#
# Then the script runs `vcs git commit` of the vcs binary. The binary does the work. It runs these
# checks in order, and it stops at the first one that fails:
#
#   1. no --no-verify, and no `-n`
#   2. the branch is not main or master
#   3. the branch name passes scripts/lint-branch-name.sh, when the project has it
#   4. the message has no AI-attribution line
#   5. the message passes the prose lint, when the project has .vale.ini and vale
#   6. the wiring holds (check-wiring.sh --ci), when the project has it
#   7. scripts/vcs-checks.sh commit, when the project has it. The project names ShellCheck and
#      any other check there
#
# Then it runs `git commit` with the same arguments and prints the whole result. It exits with
# the exit code of `git commit`. Run it as its own Bash call. Read the full result before the
# next step. See docs/Topics/VCS.md § Run the commit alone. Set `VCS_BIN` to use a binary that
# is not on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage or a refused flag, 65 the message fails,
# 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

# The staged prose gate. The binary lints the message only. A staged Markdown file with prose
# findings would pass here and then fail the Vale job in CI. So the script runs the file prose
# lint on the index before it hands the call to the binary. The lint reads the same .vale.ini and
# the same styles as CI, and it blocks on every finding that CI blocks on.
#
# A project with no .vale.ini has not adopted the lint, so the gate does nothing. A project with
# .vale.ini and no lint script, or no php, stops here with exit 69. It never passes in silence.
vcs_prepare "vcs-commit.sh"

repo_dir="."
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  if [ "${args[$i]}" = "-C" ] && [ $((i + 1)) -lt ${#args[@]} ]; then
    repo_dir="${args[$((i + 1))]}"
  fi
done

if root="$(git -C "$repo_dir" rev-parse --show-toplevel 2>/dev/null)" && [ -f "$root/.vale.ini" ] &&
  [ -n "$(git -C "$root" diff --cached --name-only --diff-filter=ACM -- '*.md' 2>/dev/null)" ]; then
  lint=""
  for candidate in \
    "$root/bin/lint-prose-quality.php" \
    "$root/.claude/agent-standards/tools/vale/lint-prose-quality.php" \
    "$here/../vale/lint-prose-quality.php"; do
    if [ -f "$candidate" ]; then
      lint="$candidate"
      break
    fi
  done
  if [ -z "$lint" ]; then
    echo "vcs-commit.sh: a staged Markdown file needs the prose lint, and lint-prose-quality.php is missing." >&2
    echo "Run: git submodule update --init --recursive. Then run the commit again." >&2
    exit 69
  fi
  if ! command -v php >/dev/null 2>&1; then
    echo "vcs-commit.sh: a staged Markdown file needs the prose lint, and php is not installed." >&2
    exit 69
  fi
  # HEAD does not exist in a repo with no commit. The empty tree stands in for it.
  base="$(git -C "$root" rev-parse --verify -q HEAD || git -C "$root" hash-object -t tree /dev/null)"
  lint_rc=0
  (cd "$root" && php "$lint" --base "$base" --staged) || lint_rc=$?
  if [ "$lint_rc" -ne 0 ]; then
    echo "vcs-commit.sh: the staged Markdown has prose findings, as listed above. Fix each one, stage the file again, and commit again." >&2
    exit 65
  fi
fi

exec "$VCS_BINARY" git commit "$@"
