#!/usr/bin/env bash
# List the feedback on open pull requests, and record the rows that a person has read.
#
# Answers: has anyone commented on, reviewed, or asked for changes on a pull request that I own,
# and have I already seen it? See docs/Topics/Forgejo-Scripts.md.
#
# The script runs `vcs pr feedback list` or `vcs pr feedback seen` of the vcs binary. The binary
# picks the forge from `origin`, and reads $VCS_TOKEN, then the tea login of the host.
# $VCS_BIN names the binary when it is not on the PATH.
#
# Output of `list`, tab-separated, no header, oldest first within each pull request: pr, kind, id,
# user, created, state, location, body, thread, resolved. `vcs help pr feedback list` tells more.
#
# Usage: vcs-feedback.sh list [--pr <n>]... [--author <login>|--all-authors] [--new]
#                             [--include-self] [--repo owner/name]
#        vcs-feedback.sh seen [--repo owner/name] < rows
# Exit 0  = done. An empty list is not an error.
# Exit 69 = the vcs binary is missing. Other exit codes come from the binary.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
case "${1:-}" in list | seen) vcs_deprecated "vcs-feedback.sh" pr "feedback $1" ;; *) vcs_deprecated "vcs-feedback.sh" pr feedback ;; esac
vcs_prepare "vcs-feedback.sh"
exec "$VCS_BINARY" pr feedback "$@"
