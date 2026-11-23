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
# The script runs `vcs ci jobs` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-ci-jobs.sh <run-id|run-address> [--repo owner/name]
# Exit 0  = printed the rows (a run with no jobs is not an error).
# Exit 1  = the call failed, or the run is not found.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-ci-jobs.sh" ci jobs "$@"
