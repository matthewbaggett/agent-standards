#!/usr/bin/env bash
# The checked replacement for a bare `git branch`, `git switch -c`, and `git checkout -b`. It
# works with a Forgejo remote and with a GitHub remote.
#
# Usage: vcs-branch.sh [-C <dir>] create <name> [<start-point>]
#        vcs-branch.sh [-C <dir>] switch <name>
#        vcs-branch.sh [-C <dir>] rename [--remote] [<old>] <new>
#        vcs-branch.sh [-C <dir>] delete <name> [--remote] [--force]
#        vcs-branch.sh [-C <dir>] list
#
# The script runs `vcs git branch` of the vcs binary. The binary does the work:
# `create` checks the name against scripts/lint-branch-name.sh, when the project has it, then
# runs `git switch -c <name> <start-point>`. With no start point it uses origin/<default
# branch>, or HEAD when origin has none. `rename` checks the new name the same way, refuses a
# dash name, and refuses the default branch as old or new. `rename --remote` also renames the
# branch on origin. On a Forgejo host it uses the branch rename call, so an open pull request
# keeps its number and moves to the new name. On another host it pushes the new name and deletes
# the old name, and the host closes a pull request on the old name. `delete`
# refuses the current branch and the default branch. It runs `git branch -d`, which refuses an
# unmerged branch. `--force` runs `git branch -D`. `--remote` also runs `git push origin
# --delete <name>`. `list` runs `git branch -vv`. It prints the whole result of the git command
# and exits with its exit code. Set `VCS_BIN` to use a binary that is not on the PATH.
#
# Exit: 0 ok, 1 a check or git failed, 64 usage, 69 the vcs binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-branch.sh" git branch "$@"
