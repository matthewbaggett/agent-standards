#!/usr/bin/env bash
# Merge the green pull requests of a repo, with no model in the loop.
#
# Answers: which open pull requests merge now, and which need a person or a model? See
# docs/Topics/Forgejo-Scripts.md.
#
# The script runs `vcs pr tick` of the vcs binary. For each open pull request the binary reads the
# live state. It merges each pull request that is open, not a draft, mergeable, based on `main`, and
# has the CI word `success` on its head commit. After each merge the binary reads the pull
# request again, and the state must say merged.
#
# MERGING IS A WRITE. The consuming repo's own merge grant covers it. A repo with no merge grant
# must run the script with --dry-run only.
#
# Output: one line per pull request that needs attention, `<WORD> <n> <head-sha>`. When nothing
# needs attention, the one line `QUIET`.
#   MERGED                 merged, and the head commit is on origin/main.
#   MERGED-BUT-NOT-LANDED  the merge call succeeded, but the head commit is not on origin/main.
#   MERGE-FAILED           the merge call failed, and the head commit is not on origin/main.
#   RED                    not a draft, and CI is `failure`.
#   NOT-MERGEABLE          not a draft, CI is not `failure`, and the server says not mergeable.
#                          The line ends with `ci=<word>`.
#   DRAFT-GREEN            a draft with CI `success`.
#   DRAFT-RED              a draft with CI `failure`.
#   WOULD-MERGE            with --dry-run only: the pull request would merge. Nothing merged.
# A pending, green, non-main-base pull request prints nothing.
#
# The binary runs in the git checkout of the current directory.
#
# Usage: vcs-tick-merge.sh [--dry-run] [--repo owner/name]
# Exit 0  = it ran. The lines say what happened. A failed merge is a line, not an exit code.
# Exit 1  = the list of pull requests could not be read.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
vcs_deprecated "vcs-tick-merge.sh" pr tick

# The `vcs` binary does this job: `vcs pr tick`. It reads $VCS_TOKEN, then the tea login of the
# host. $VCS_BIN names the binary when it is not on the PATH.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -z "$vcs_bin" ] || [ ! -x "$vcs_bin" ]; then
  echo "vcs-tick-merge.sh: the vcs binary is missing. Install it from the releases of packages/vcs, or set VCS_BIN." >&2
  exit 69
fi
exec "$vcs_bin" pr tick "$@"
