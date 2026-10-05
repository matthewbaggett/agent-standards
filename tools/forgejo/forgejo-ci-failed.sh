#!/usr/bin/env bash
# List the red CI jobs of a pull request or a commit, with the ids that the log script needs.
#
# Answers: which jobs failed on this commit, what are their ids, and what did each one say first?
# See docs/Topics/Forgejo-Scripts.md. Read the whole log of a row with forgejo-ci-log.sh <job-id>.
#
# Output, tab-separated, no header, one row for each red status (failure or error): run-id, job-id,
# job-name, first-error.
#   run-id       the global id of the run. It is not the run index in the web address.
#   job-id       the global id of the job. It is not the job index in the web address.
#   job-name     the name of the job, as the run lists it.
#   first-error  the text of the first `::error::` line in the log of the job. Empty when the log
#                holds none. `(log unreadable)` when three reads of the log failed. READ THIS
#                COLUMN before you call a failure an E2E fault. A job such as `E2E (Playwright)`
#                can stop before a test runs, with `E2E_STOPPED: ... This is not an E2E failure.`
#
# A commit status holds a web address such as `.../actions/runs/12862/jobs/6`. The 12862 is the run
# index and the 6 is the job index. The API takes the run id and the job id, and the two pairs
# differ. The offset between an index and an id changes from run to run, so no sum finds one. The
# script finds the run by its index in the run list of the commit, then the job by its name, then
# by its place in the job list.
#
# The script checks that the commit of each run equals the commit it asked about. For a pull
# request that is the head commit. A run of another commit means a wrong log, and a wrong log that
# passed looks like proof of a flake. On a difference the script prints no row and exits 1.
#
# The run list is read with `page=1`, because a read with no `page` ignores `limit` and returns
# every run. The log reads go one after the other, and each makes up to three tries. See
# forgejo-ci-log.sh.
#
# <target> is a pull request index (1 to 6 digits) or a commit sha (7 to 40 hex characters).
#
# Tools: `fj` has no raw API. So the order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl
# forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# Usage: forgejo-ci-failed.sh <pr-index|sha> [--repo owner/name]
# Exit 0  = printed the rows (a commit with no red status prints nothing).
# Exit 1  = a call failed, the target is not found, or a run belongs to another commit.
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

target=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$target" ] || usage; target="$1"; shift ;;
  esac
done
[[ "$target" =~ ^[0-9]{1,6}$ ]] || [[ "$target" =~ ^[0-9A-Fa-f]{7,40}$ ]] || usage

forgejo_resolve_repo "$repo"

# The commit to check. A pull request gives its head commit. A short sha becomes the full sha,
# because the run list filters on the full one.
if [[ "$target" =~ ^[0-9]{1,6}$ ]]; then
  forgejo_api "repos/$FORGEJO_REPO/pulls/$target"
  sha="$(jq -r '.head.sha // empty' <<<"$FORGEJO_BODY")"
  [ -n "$sha" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server gave no head commit for pull request $target"
else
  sha="$target"
  if [ "${#sha}" -ne 40 ]; then
    forgejo_api "repos/$FORGEJO_REPO/git/commits/$sha"
    sha="$(jq -r '.sha // empty' <<<"$FORGEJO_BODY")"
    [ -n "$sha" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server did not find commit $target"
  fi
fi
sha="$(tr 'A-F' 'a-f' <<<"$sha")"

forgejo_status_rows "$sha"
# One line for each red status: the context, then the run index and the job index of its address.
# A status with no Actions address has no run, so the script names it on stderr and skips it.
reds="$(jq -r '.[] | select(.status == "failure" or .status == "error")
  | (.target_url // "") as $u
  | ($u | capture("/actions/runs/(?<r>[0-9]+)/jobs/(?<j>[0-9]+)$")? // {r: "", j: ""}) as $m
  | [ .context, $m.r, $m.j ] | @tsv' <<<"$FORGEJO_BODY")"

[ -n "$reds" ] || { forgejo_tool_line; exit 0; }

# The runs of the commit. `page=1` is not optional: with no `page` the server ignores `limit`.
forgejo_api "repos/$FORGEJO_REPO/actions/runs?page=1&limit=50&head_sha=$sha"
runs="$FORGEJO_BODY"
jq -e 'type == "object" and (.workflow_runs | type == "array")' <<<"$runs" >/dev/null 2>&1 \
  || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a run list"

rows=""
while IFS=$'\t' read -r context run_index job_index; do
  if [ -z "$run_index" ]; then
    echo "forgejo: the status '$context' has no run address, so it has no job to read. Skipped" >&2
    continue
  fi
  run="$(jq -c --argjson i "$run_index" '[.workflow_runs[] | select(.index_in_repo == $i)] | first // empty' <<<"$runs")"
  [ -n "$run" ] || forgejo_die "$FORGEJO_EX_FAIL" \
    "run index $run_index of '$context' is not among the runs of commit $sha. Printed nothing"
  run_id="$(jq -r '.id' <<<"$run")"
  run_sha="$(jq -r '.commit_sha // ""' <<<"$run" | tr 'A-F' 'a-f')"
  [ "$run_sha" = "$sha" ] || forgejo_die "$FORGEJO_EX_FAIL" \
    "run $run_id belongs to commit ${run_sha:-?}, not to $sha. That log would be a wrong log. Printed nothing"

  forgejo_api "repos/$FORGEJO_REPO/actions/runs/$run_id/jobs"
  # This Forgejo sends a bare array. A newer one may wrap it as {"workflow_jobs": [...]}.
  jobs="$(jq -c 'if type == "array" then . elif type == "object" and (.workflow_jobs | type == "array") then .workflow_jobs else empty end' <<<"$FORGEJO_BODY")"
  [ -n "$jobs" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a job list for run $run_id"

  # The context reads `<workflow> / <job name> (<event>)`. Find the job by its name, and take the
  # newest attempt. Without a name match, the job index is the place in the list sorted by id.
  name="$(sed -E 's#^[^/]*/ ##; s# \([a-z_]+\)$##' <<<"$context")"
  job="$(jq -c --arg n "$name" --argjson i "$job_index" '
      sort_by(.id) as $all
      | ([$all[] | select(.name == $n)] | sort_by(.attempt // 1) | last)
        // $all[$i] // empty' <<<"$jobs")"
  [ -n "$job" ] || forgejo_die "$FORGEJO_EX_FAIL" "run $run_id has no job '$name' and no job at index $job_index"
  job_id="$(jq -r '.id' <<<"$job")"
  job_name="$(jq -j '.name // ""' <<<"$job" | forgejo_field)"

  # One log read at a time, up to three tries each.
  if forgejo_api_retry "repos/$FORGEJO_REPO/actions/jobs/$job_id/logs"; then
    first_error="$(forgejo_clean <<<"$FORGEJO_BODY" \
      | sed -n -E 's/^.*::error( [^:]*)?::(.*)$/\2/p' | head -n1 | tr -d "\n" | forgejo_field)"
  else
    echo "forgejo: could not read the log of job $job_id after three tries" >&2
    first_error="(log unreadable)"
  fi
  rows+="$(printf '%s\t%s\t%s\t%s' "$run_id" "$job_id" "$job_name" "$first_error")"$'\n'
done <<<"$reds"

# Print only now, so a refused run leaves no row behind.
printf '%s' "$rows" | forgejo_clean

forgejo_tool_line
