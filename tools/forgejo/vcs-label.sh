#!/usr/bin/env bash
# List the labels of the repo, make a new label, or rename one.
#
# Answers: which labels exist, with which colour, and how do I add or rename one without naming a
# tool? To put a label on an issue, see forgejo-issue.sh label. See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each label: id, name, color, description. The color is six hex digits,
#           with no leading #.
#   create  ok
#   rename  ok
#
# The script runs `vcs label <verb>` of the vcs binary. The binary lints the description before it
# sends anything. It does not lint a name, because a name is a tag, not prose. It prints no
# `forgejo: tool=` line.
#
# Usage: forgejo-label.sh list [--repo owner/name]
#        forgejo-label.sh create <name> <color> [--desc <text>] [--repo owner/name]
#        forgejo-label.sh rename <id> <name> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, the label exists already, or the id is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-label.sh" label "${1:-}" "${@:2}"
