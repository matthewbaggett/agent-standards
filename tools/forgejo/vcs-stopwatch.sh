#!/usr/bin/env bash
# List the stopwatches that run for the logged-in user, one line for each.
#
# Answers: did a session leave a stopwatch running? Forgejo keeps one stopwatch for each user on
# the whole instance, and this project doesn't use it. Before a sweep, this list must be empty.
# See docs/Topics/Forgejo-Scripts.md and docs/Topics/VCS.md.
#
# Output, tab-separated, no header: repo, issue, seconds, created.
#   repo     owner/name of the repo that holds the issue.
#   issue    the issue index.
#   seconds  the time the stopwatch has run, in seconds.
#   created  the start time, as Forgejo gives it.
# No rows means no stopwatch runs. With --check, the script exits 2 when at least one runs, so
# `forgejo-stopwatch.sh --check` works as a gate. Exit 2 says "found", not "failed".
#
# The call covers the whole instance for the logged-in user, not one repo. So there is no --repo.
# The host comes from the origin remote, or from FORGEJO_HOST.
#
# Tools: `fj` has no stopwatch, so the order is `tea api`, then `curl --netrc`. The endpoint
# needs a login, so `curl` needs a `~/.netrc` line. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# The script runs `vcs stopwatch list` of the vcs binary when the binary has that verb. A machine
# with no binary keeps the old path below. A later release drops the old path.
#
# Usage: forgejo-stopwatch.sh [--check]
# Exit 0  = printed the rows (none is fine).
# Exit 1  = the call failed.
# Exit 2  = --check found a running stopwatch.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" stopwatch list --probe 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-stopwatch.sh" stopwatch list "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) check=1; shift ;;
    *) usage ;;
  esac
done

forgejo_resolve_repo ""

forgejo_api_pages "user/stopwatches"

rows="$(jq -r '
  .[]
  | [ ((.repo_owner_name // "") + "/" + (.repo_name // "")),
      ((.issue_index // "") | tostring),
      ((.seconds // 0) | tostring),
      ((.created // "") | tostring) ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean)"
[ -z "$rows" ] || printf '%s\n' "$rows"

forgejo_tool_line
[ "$check" -eq 0 ] || [ -z "$rows" ] || exit 2
