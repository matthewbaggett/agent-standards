#!/usr/bin/env bash
# Log time on an issue, list the time entries, or total them.
#
# Answers: how do I log minutes on an issue, see what is logged, and add it up, without naming a
# tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   add     ok, the new total of the issue in seconds, and that total as h-m-s
#   list    one row for each entry: time-id, user, seconds, created, issue. The issue is its
#           number.
#   total   one row: seconds, h-m-s. For example `5100  1h25m0s`, tab-separated.
#
# A duration is hours, minutes, and seconds, each optional, in that order. For example 1h25m,
# 90m, 45s, or 2h5m30s. The h-m-s text always has all three parts.
#
# `list` and `total` take an issue number, or none for the whole repo. --mine keeps only the
# entries of the logged-in user.
#
# The script runs `vcs time <verb>` of the vcs binary. A write makes one attempt, because a retry
# could log the time twice. The script prints no `forgejo: tool=` line.
#
# Usage: forgejo-time.sh add <n> <duration> [--repo owner/name]
#        forgejo-time.sh list [<n>] [--mine] [--repo owner/name]
#        forgejo-time.sh total [<n>] [--mine] [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the issue is not found.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-time.sh" time "${1:-}" "${@:2}"
