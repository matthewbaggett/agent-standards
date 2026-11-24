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
# The script runs `vcs ci log` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-ci-log.sh <job-id> [--tail <n>] [--repo owner/name]
# Exit 0  = printed the log (a job with no log yet prints nothing).
# Exit 1  = the call failed, or the job is not found, or the job has no log file. A wrapper job
#           (a call to a reusable workflow) has no log file. The script says so on stderr.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-ci-log.sh" ci log "$@"
