#!/usr/bin/env bash
# List pull requests, one line for each.
#
# Answers: which pull requests are open, and what state is each in? See
# docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header, newest first: index, title, head, base, mergeable, ci, labels,
# milestone.
#   head, base  branch names.
#   mergeable   true or false, as Forgejo reports it.
#   ci          empty, unless --ci is set. Then it is failure, pending, warning, success, or none, as
#               forgejo-pr-status.sh gives it. It costs one more request for each pull request.
#   labels      label names, comma-separated. Empty when none.
#   milestone   the milestone title. Empty when none.
# --label and --milestone keep only the pull requests that match. A repeated --label keeps only
# pull requests that carry every label. The script filters on its own side, after it reads every
# page, so the filter works the same for each tool. Titles lose any tab or newline.
# --limit keeps the newest <n> rows after the filter.
#
# The script runs `vcs pr list` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-pr-list.sh [--state open|closed|all] [--label <name>]... [--milestone <title>] [--ci] [--limit <n>] [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_join_labels "$@"
vcs_exec "vcs-pr-list.sh" pr list ${VCS_ARGS[@]+"${VCS_ARGS[@]}"}
