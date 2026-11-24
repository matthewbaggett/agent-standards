#!/usr/bin/env bash
# List CI runs, one line for each, newest first.
#
# Answers: which runs did CI make, and how did each one end? See docs/Topics/Forgejo-Scripts.md.
# Take a run-id from the first column to list its jobs with forgejo-ci-jobs.sh.
#
# Output, tab-separated, no header: run-id, index, status, branch, head-sha, title, url.
#   run-id    the global id. forgejo-ci-jobs.sh takes this one.
#   index     the number in the web address and in the list on the site, such as 1148.
#   status    success, failure, running, waiting, cancelled, and so on, as Forgejo gives it. The
#             server leaves `conclusion` null, so status holds the outcome.
#   branch    the ref of the run. A push run holds the branch name, such as main. A pull request
#             run holds `#<n>`, such as #222. The server gives no branch name for a pull request.
#   head-sha  the commit the run tested.
# --branch keeps the runs whose branch column equals the value. --sha keeps the runs of one
# commit. --status keeps one status. --limit keeps the newest <n> rows. The default is 20.
# --limit 0 reads every run, up to 1000.
#
# The script filters on its own side, and reads 50 runs a page until it holds enough rows. On this
# Forgejo a request with no `page` ignores `limit` and returns every run: 16 MB and 10 seconds. A
# request with `page` honours `limit`. So the script always sends `page`. The `branch` filter of
# the server does nothing. A full 40-character --sha adds a server filter, which does work.
#
# The script runs `vcs ci runs` of the vcs binary. It prints no `forgejo: tool=` line.
#
# Usage: forgejo-ci-runs.sh [--branch <name|#n>] [--sha <sha>] [--status <status>] [--limit <n>] [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "vcs-ci-runs.sh" ci runs "$@"
