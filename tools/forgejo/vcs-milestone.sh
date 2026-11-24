#!/usr/bin/env bash
# List the milestones of the repo, view one, or make a new one.
#
# Answers: which milestones exist, how far each one is, and how do I add one without naming a
# tool? To put an issue in a milestone, see forgejo-issue.sh edit --milestone.
# See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each milestone: id, title, state, open, closed, due. The due date is
#           YYYY-MM-DD, or empty.
#   view    one row: id, title, state, open, closed, due, description. The description fits on
#           one line. Each newline becomes the two characters \n.
#   create  ok
#
# The script runs `vcs milestone <verb>` of the vcs binary. The binary lints the title and the
# description before it sends anything. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-milestone.sh list [--state open|closed|all] [--repo owner/name]
#        forgejo-milestone.sh view <id|title> [--repo owner/name]
#        forgejo-milestone.sh create <title> [--due YYYY-MM-DD] [--desc <text>] [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, the milestone is not found, or the title exists already.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-milestone.sh" milestone "${1:-}" "${@:2}"
