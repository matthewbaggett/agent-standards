#!/usr/bin/env bash
# List the CI runners of the whole instance, one line for each runner.
#
# Answers: which runners exist, and which labels does each one take? Match the runner `uuid` of a
# failed job log to a name here. See docs/Topics/Forgejo-Scripts.md and
# skills/triage-loop/ROUND.md.
#
# Output, tab-separated, no header: id, name, status, labels, uuid, version. Sorted by id.
#   id       the runner id.
#   name     the runner name.
#   status   active, idle, offline, or another word that Forgejo gives.
#   labels   the runner labels, as a comma list. Empty when the runner has none.
#   uuid     the uuid that the first line of a job log names.
#   version  the runner version.
#
# The call is `GET /admin/actions/runners`. It needs a token with the `read:admin` scope, from an
# admin user. The repo form and the org form of the call return an empty list for runners that the
# whole instance shares, so this script does not use them. There is no `--repo`: the list is not
# for one repo. The host comes from the origin remote, or from FORGEJO_HOST.
#
# A missing token, a token with too little scope, or a user who is not an admin makes the server
# answer 401 or 403. The script then exits 77 and prints one line on stderr with the words of the
# server. It prints no rows, and it does not try another route. Ask an admin for the list.
#
# Tools: `fj` has no runner list, so the order is `tea api`, then `curl --netrc`.
# FORGEJO_TOOL=tea|curl forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# The script runs `vcs runners list` of the vcs binary when the binary has that verb. A machine
# with no binary keeps the old path below. A later release drops the old path.
#
# Usage: forgejo-runners.sh
# Exit 0  = printed the rows (no runner is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.
# Exit 77 = the server refused the token. It is missing, too weak, or not an admin.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" runners list --probe 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-runners.sh" runners list "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

[ $# -eq 0 ] || usage

forgejo_resolve_repo ""

FORGEJO_ERR_FILE="$(mktemp)"
trap 'rm -f "$FORGEJO_ERR_FILE"' EXIT
export FORGEJO_ERR_FILE

forgejo_api_pages "admin/actions/runners"

jq -r '
  sort_by(.id)
  | .[]
  | [ ((.id // "") | tostring),
      (.name // ""),
      (.status // ""),
      ((.labels // []) | map(.name? // .) | join(",")),
      (.uuid // ""),
      (.version // "") ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean

forgejo_tool_line
