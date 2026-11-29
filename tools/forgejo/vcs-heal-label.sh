#!/usr/bin/env bash
# Mark a pull request that the pr-patrol heals, and clear the mark when the healing is over.
#
# Answers: which pull requests does a worker heal right now, and which marks are stale? See
# docs/Topics/Forgejo-Scripts.md.
#
# The mark is a red label, `➕healing` by default. $VCS_HEAL_LABEL changes the name. The script
# runs `vcs pr heal` of the vcs binary.
#
# Output, tab-separated, no header:
#   ensure   created or exists
#   add      ok
#   remove   ok, or absent when the pull request had no mark
#   sweep    one row for each mark cleared: cleared, index, reason. The reason is `no-worker`,
#            `healthy`, or `closed`. No row means every mark is live.
#
# Rules the patrol follows:
#   - Put the mark on at the start of a heal (`add`).
#   - Take it off when the heal stops, however it stops (`remove`).
#   - A pass of the patrol runs `sweep --live <indexes>`. <indexes> is the comma-separated list of
#     pull requests that a live worker owns now. A marked pull request outside the list loses its
#     mark. So does a marked pull request whose CI is `success` and that is mergeable.
#
# Usage: vcs-heal-label.sh ensure [--repo owner/name]
#        vcs-heal-label.sh add <pr> [--repo owner/name]
#        vcs-heal-label.sh remove <pr> [--repo owner/name]
#        vcs-heal-label.sh sweep --live <n,n,...|none> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = a call failed.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver. Other exit codes come from the binary.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
vcs_deprecated "vcs-heal-label.sh" pr heal

# The `vcs` binary does this job: `vcs pr heal`. It reads $VCS_TOKEN, then the tea login of the
# host. $VCS_BIN names the binary when it is not on the PATH.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -z "$vcs_bin" ] || [ ! -x "$vcs_bin" ]; then
  echo "vcs-heal-label.sh: the vcs binary is missing. Install it from the releases of packages/vcs, or set VCS_BIN." >&2
  exit 69
fi
exec "$vcs_bin" pr heal "$@"
