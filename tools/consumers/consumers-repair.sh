#!/usr/bin/env bash
# Open a repair pull request for each consumer that the hourly check found a gap in. It reads the
# lines that bin/hourly-qc.sh prints and runs consumers-restamp-pr.sh --open for each consumer.
# A consumer that fails does not stop the rest. See docs/Topics/Consumers.md.
#
# Usage: consumers-repair.sh <findings-file>
# stdout: one line for each consumer with a gap: `consumer-repair: <repo>: <result>`
# Exit 0  = each consumer has a result, or no consumer has a gap.
# Exit 1  = at least one consumer failed.
# Exit 64 = usage error.
# env:    VCS_TOKEN             a token with write access to the consumers.
#         CONSUMERS_RESTAMP_PR  the restamp script. Default: consumers-restamp-pr.sh beside this one.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESTAMP=${CONSUMERS_RESTAMP_PR:-$HERE/consumers-restamp-pr.sh}

findings=${1:-}
[ -f "$findings" ] || { echo "usage: consumers-repair.sh <findings-file>" >&2; exit 64; }

err=$(mktemp)
trap 'rm -f "$err"' EXIT

failed=0
mapfile -t repos < <(sed -n 's/^hourly-qc: consumer \([^ ]*\) lacks the restamp job.*/\1/p' "$findings")
for repo in ${repos[@]+"${repos[@]}"}; do
  if out=$("$RESTAMP" --repo "$repo" --open 2>"$err"); then
    echo "consumer-repair: $repo: ${out:-nothing to do}"
  else
    echo "consumer-repair: $repo: $(tail -n 1 "$err")"
    failed=1
  fi
done
exit "$failed"
