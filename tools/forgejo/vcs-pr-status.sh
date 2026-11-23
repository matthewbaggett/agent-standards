#!/usr/bin/env bash
# Print the state of one pull request on one line: is it open, a draft, mergeable, and green?
#
# Answers: can this pull request merge, and if not, why? See docs/Topics/Forgejo-Scripts.md.
#
# Output, one row, tab-separated, no header:
#   state            open, closed, or merged.
#   draft            true or false.
#   mergeable        true or false, as Forgejo reports it. One field has three causes: a draft, a
#                    conflict, or a missing review. Read draft and conflicted_files next to it.
#   conflicted_files the conflicting paths, comma-separated. Empty when the server gives none.
#                    This Forgejo gives null for a real conflict too, so empty does not prove the
#                    merge is clean. Test the merge with git when it matters.
#   ci               failure, pending, warning, success, or none. The worst newest status of the
#                    head commit wins. The binary works it out.
#   head-sha         the full sha of the head commit.
#   url              the web address of the pull request.
#   pushed           with --pushed only: an eighth and last column. The commit time of the head
#                    commit, in UTC, such as 2026-10-17T10:00:00Z. A comment or a label change
#                    never moves it, so it measures idle time. It costs one more request.
#
# The script runs `vcs pr status` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-pr-status.sh <n> [--pushed] [--repo owner/name]
# Exit 0  = printed the row.
# Exit 1  = the call failed, or the pull request is not found.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-pr-status.sh" pr status "$@"
