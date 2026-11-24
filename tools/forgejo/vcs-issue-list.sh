#!/usr/bin/env bash
# List issues, or search them, one line for each.
#
# Answers: which issues match this state, label, milestone, or text? It replaces `fj issue search`
# and `tea issues list`. See docs/Topics/Forgejo-Scripts.md. A pull request is not an issue here.
# For pull requests, see forgejo-pr-list.sh.
#
# Output, tab-separated, no header, newest first: index, title, state, labels, milestone.
#   labels     label names, comma-separated. Empty when none.
#   milestone  the milestone title. Empty when none.
# --label takes a name and may repeat. An issue must carry every label. --milestone takes a title
# or a numeric id. --query is a text search over the title and the body. The server filters, and
# the script filters again, because the server returns every issue for a label or a milestone that
# does not exist. Titles lose any tab or newline. --limit keeps the newest <n> rows.
#
# The script runs `vcs issue list` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-issue-list.sh [--state open|closed|all] [--label <name>]... [--milestone <title>] [--query <text>] [--limit <n>] [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_join_labels "$@"
vcs_exec "vcs-issue-list.sh" issue list ${VCS_ARGS[@]+"${VCS_ARGS[@]}"}
