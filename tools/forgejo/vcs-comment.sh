#!/usr/bin/env bash
# List, edit, or delete the comments of an issue or a pull request.
#
# Answers: how do I read a comment id, fix a comment, or release a claim comment without naming
# a tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each comment: comment-id, user, created, body, updated. The body is on
#           one line. A newline in it is the two characters \n. A tab in it is a space. The
#           updated time is last, so the body stays in column 4. It is the edit time. A
#           comment never edited shows its created time.
#   edit    ok
#   delete  ok
#
# The script runs `vcs comment <verb>` of the vcs binary. The binary lints the body before it
# sends anything, and it adds a hidden trace line to the body that `edit` sends.
# `--trace <skill>[:<step>]` fills the skill and the step. `$FORGEJO_TRACE` is the fallback. An
# exact claim line gets no trace line. The script prints no `forgejo: tool=` line.
#
# Usage: forgejo-comment.sh list <n> [--repo owner/name]
#        forgejo-comment.sh edit <comment-id> --body-file <file> [--repo owner/name]
#        forgejo-comment.sh delete <comment-id> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the comment is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-comment.sh" comment "${1:-}" "${@:2}"
