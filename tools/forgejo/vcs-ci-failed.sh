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
# The script runs `vcs ci failed` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-ci-failed.sh <pr-index|sha> [--repo owner/name]
# Exit 0  = printed the rows (a commit with no red status prints nothing).
# Exit 1  = a call failed, the target is not found, or a run belongs to another commit.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-ci-failed.sh" ci failed "$@"
