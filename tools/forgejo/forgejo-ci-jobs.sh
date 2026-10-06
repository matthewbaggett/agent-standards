#!/usr/bin/env bash
# List the jobs of one CI run, one line for each.
#
# Answers: which jobs did this run have, and which one failed? See
# docs/Topics/Forgejo-Scripts.md. Take a job-id from the first column to read its log with
# forgejo-ci-log.sh. Get the run-id from forgejo-ci-runs.sh.
#
# Output, tab-separated, no header: job-id, name, status, attempt, note.
#   job-id   the id that forgejo-ci-log.sh takes. It is not the task id.
#   status   success, failure, running, waiting, cancelled, skipped, and so on, as Forgejo gives
#            it.
#   attempt  the attempt number. A re-run of one job adds a row with a higher number.
#   note     `no-log` on a wrapper job: a job that calls a reusable workflow and has no runner, so
#            forgejo-ci-log.sh finds no log. Empty on every other job. Read the log of the called
#            job, which has a similar name.
#
# Tools: `fj actions` has no job list, and `tea actions runs view` breaks on this server, because
# the job list is a bare array. So the order is `tea api`, then `curl --netrc`.
# FORGEJO_TOOL=tea|curl forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-ci-jobs.sh <run-id> [--repo owner/name]
# Exit 0  = printed the rows (a run with no jobs is not an error).
# Exit 1  = the call failed, or the run is not found.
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

run=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$run" ] || usage; run="$1"; shift ;;
  esac
done
[[ "$run" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api "repos/$FORGEJO_REPO/actions/runs/$run/jobs"
# This Forgejo sends a bare array. A newer one may wrap it as {"workflow_jobs": [...]}. Read both.
jobs="$(jq -c 'if type == "array" then . elif type == "object" and (.workflow_jobs | type == "array") then .workflow_jobs else empty end' <<<"$FORGEJO_BODY")"
[ -n "$jobs" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a job list for run $run"

# A wrapper job calls a reusable workflow. It has no `runs_on` and no log. Its task has no log
# file, so the server answers 500 to a log read. The called job has the log.
jq -r '
  sort_by(.id)
  | .[]
  | [ (.id | tostring),
      (.name // ""),
      (.status // ""),
      ((.attempt // 1) | tostring),
      (if ((.runs_on // []) | length) == 0 then "no-log" else "" end) ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$jobs" | forgejo_clean

forgejo_tool_line
