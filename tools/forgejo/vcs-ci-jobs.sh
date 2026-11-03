#!/usr/bin/env bash
# List the jobs of one CI run, one line for each.
#
# Answers: which jobs did this run have, and which one failed? See
# docs/Topics/Forgejo-Scripts.md. Take a job-id from the first column to read its log with
# forgejo-ci-log.sh. Get the run-id from forgejo-ci-runs.sh.
#
# The web address of a run, such as https://git.grey.ooo/o/r/actions/runs/1835, holds the run's
# number, not its run-id. Give the whole address, and the script finds the run-id. It reads the
# newest 250 runs. A bare number is always a run-id.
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
# Usage: forgejo-ci-jobs.sh <run-id|run-address> [--repo owner/name]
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
index=""
if [[ "$run" =~ ^https?://[^/]+/([^/]+/[^/]+)/actions/runs/([0-9]+)(/.*)?$ ]]; then
  [ -n "$repo" ] || repo="${BASH_REMATCH[1]}"
  index="${BASH_REMATCH[2]}"
  run=""
elif ! [[ "$run" =~ ^[0-9]+$ ]]; then
  usage
fi

forgejo_resolve_repo "$repo"

# The address gives the number of the run. Find the run-id in the list of runs, newest first.
if [ -n "$index" ]; then
  for page in 1 2 3 4 5; do
    forgejo_api "repos/$FORGEJO_REPO/actions/runs?limit=50&page=$page"
    run="$(jq -r --arg n "$index" '[.workflow_runs[]? | select((.html_url // "") | test("/actions/runs/" + $n + "$")) | .id][0] // empty' <<<"$FORGEJO_BODY")"
    [ -z "$run" ] || break
    [ "$(jq '.workflow_runs | length' <<<"$FORGEJO_BODY")" -eq 50 ] || break
  done
  [ -n "$run" ] || forgejo_die "$FORGEJO_EX_FAIL" "run number $index is not in the newest 250 runs"
fi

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
