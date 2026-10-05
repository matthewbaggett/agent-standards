#!/usr/bin/env bash
# Print the log of one CI job, as the runner wrote it.
#
# Answers: why did this job fail? See docs/Topics/Forgejo-Scripts.md. Get the job-id from
# forgejo-ci-jobs.sh.
#
# Output: the plain log text, one runner line on each line. Each line starts with a time stamp.
# The script strips terminal colour codes and nothing else. --tail <n> keeps the last <n> lines.
# This script prints no columns.
#
# A busy server answers a log read with `504 Gateway Timeout`, and the same read works a moment
# later. So the script makes up to three tries, one after the other, and waits FORGEJO_RETRY_SLEEP
# seconds (default 2) between them. Run one log read at a time. Five at once all got a 504.
#
# Tools: `fj actions` has no log command. `GET /actions/jobs/{id}/logs` answers in plain text on
# this server. So the order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl forces one.
# The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-ci-log.sh <job-id> [--tail <n>] [--repo owner/name]
# Exit 0  = printed the log (a job with no log yet prints nothing).
# Exit 1  = the call failed, or the job is not found.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

job=""
tail_n=0
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --tail) [ $# -ge 2 ] || usage; tail_n="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$job" ] || usage; job="$1"; shift ;;
  esac
done
[[ "$job" =~ ^[0-9]+$ ]] || usage
[[ "$tail_n" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api_retry "repos/$FORGEJO_REPO/actions/jobs/$job/logs" || exit $?

# The body is text, not JSON. A run of lines, and the shell trims the last newline.
if [ -n "$FORGEJO_BODY" ]; then
  if [ "$tail_n" -gt 0 ]; then
    printf '%s\n' "$FORGEJO_BODY" | tail -n "$tail_n" | forgejo_clean
  else
    printf '%s\n' "$FORGEJO_BODY" | forgejo_clean
  fi
fi

forgejo_tool_line
