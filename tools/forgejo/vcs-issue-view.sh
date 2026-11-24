#!/usr/bin/env bash
# Print one issue: a header row, a blank line, the body, then each comment.
#
# Answers: what does this issue say, and what are its state, labels, and milestone? See
# docs/Topics/Forgejo-Scripts.md. It works for a pull request too, because Forgejo stores a pull
# request as an issue. For the merge state of a pull request, see forgejo-pr-status.sh.
#
# Output:
#   Line 1, tab-separated: index, title, state, labels, milestone, id, url.
#     labels     label names, comma-separated. Empty when none.
#     milestone  the milestone title. Empty when none.
#     id         the global id of the issue, which differs from the index.
#   Line 2 is blank.
#   Line 3 on is the body, with its own newlines and no carriage return, and one newline at the end.
#   Each comment follows: a blank line, a row of `comment`, the writer, and the date, then the text.
#
# The script runs `vcs issue view` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-issue-view.sh <n> [--repo owner/name]
# Exit 0  = printed the issue.
# Exit 1  = the call failed, or the issue is not found.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-issue-view.sh" issue view "$@"
