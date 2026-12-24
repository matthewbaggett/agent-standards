#!/usr/bin/env bash
# Attach files to an issue or a pull request through `vcs attach`. See
# docs/Topics/Forgejo-Scripts.md.
#
# Usage: vcs-attach.sh <index> <file>... [--repo owner/name] [--comment] [--title <text>]
#
# The script adds two things to `vcs attach`. The host is git.grey.ooo. The tea login is
# FORGEJO_TEA_LOGIN, default forgejo-mcp, the `robot` user. VCS_TOKEN and FORGEJO_TOKEN_FILE
# still win over the tea login.
#
# Exit: the exit code of `vcs attach`, or 69 when the binary is missing.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
vcs_prepare "vcs-attach.sh" attach
export FORGEJO_TEA_LOGIN="${FORGEJO_TEA_LOGIN:-forgejo-mcp}"
exec "$VCS_BINARY" attach --host git.grey.ooo "$@"
