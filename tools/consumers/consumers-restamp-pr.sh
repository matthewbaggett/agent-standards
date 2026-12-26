#!/usr/bin/env bash
# Print the plan for one pull request that gives a consumer the restamp job. It is a dry run. It
# opens no pull request, and it clones nothing.
#
# The sweep (consumers-sweep.sh --ci-gaps) names each consumer that lacks a part:
#   - .github/workflows/restamp-agent-standards.yml, or a current copy of it
#   - a workflow that checks out with `submodules: true`
#   - a workflow step that runs `check-wiring.sh --ci`
# This script reads the sweep row of one consumer. It prints the steps that add the missing parts,
# the branch name, and the pull request text. A person, or a session with a go-ahead, runs the
# steps. The script has no mode that opens the pull request. See docs/Topics/Consumers.md.
#
# Usage: consumers-restamp-pr.sh --repo owner/name [--registry <file>]
# stdout: the plan. Nothing when the consumer lacks no part.
# Exit 0  = the plan printed, or the consumer lacks nothing.
# Exit 64 = usage error.
# Exit 1  = the sweep call failed, or the token can't read the consumer.
# env:    CONSUMERS_SWEEP  the sweep script. Default: consumers-sweep.sh beside this script.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWEEP=${CONSUMERS_SWEEP:-$HERE/consumers-sweep.sh}
HOST=${FORGEJO_HOST:-https://git.grey.ooo}
repo="" registry=()

while [ $# -gt 0 ]; do
  case $1 in
    --repo) repo=${2:?--repo needs owner/name}; shift 2 ;;
    --registry) registry=(--registry "${2:?--registry needs a file}"); shift 2 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "consumers-restamp-pr: unknown argument: $1" >&2; exit 64 ;;
  esac
done
[ -n "$repo" ] || { echo "consumers-restamp-pr: --repo is required" >&2; exit 64; }

rc=0
row=$("$SWEEP" --repo "$repo" --ci-gaps ${registry[@]+"${registry[@]}"} 2>/dev/null | tail -n +2) || rc=$?
# Exit 1 with a row is a gap. Exit 1 with no row is a failed call.
if [ -z "$row" ]; then
  [ "$rc" -eq 0 ] || { echo "consumers-restamp-pr: the sweep failed for $repo" >&2; exit 1; }
  echo "consumers-restamp-pr: $repo lacks no part. No pull request needed." >&2
  exit 0
fi
if [ "$(cut -f9 <<<"$row")" = unreadable ]; then
  echo "consumers-restamp-pr: can't read $repo. Use a token that has access to it." >&2
  exit 1
fi

restamp=$(cut -f7 <<<"$row")
ci=$(cut -f8 <<<"$row")
branch=fix/restamp-agent-standards
name=${repo##*/}

parts=()
case $restamp in
  missing) parts+=("add .github/workflows/restamp-agent-standards.yml") ;;
  stale) parts+=("refresh .github/workflows/restamp-agent-standards.yml") ;;
esac
case $ci in
  ok | n/a) ;;
  *) parts+=("add .github/workflows/check-agent-standards-wiring.yml, which checks out with submodules: true and runs check-wiring.sh --ci") ;;
esac

echo "# Dry run for $repo. Nothing was cloned or opened."
echo "# sweep row: restamp=$restamp ci=$ci"
echo "# The pull request will:"
printf '#   - %s\n' "${parts[@]}"
cat <<PLAN

git clone --recurse-submodules $HOST/$repo.git "\$(mktemp -d)/$name" && cd "\$_"
vcs git branch create $branch
.claude/agent-standards/bin/install.sh        # copies the missing workflow templates
.claude/agent-standards/bin/install.sh --check
vcs git commit -m "Add the agent-standards restamp job"
vcs git push
vcs pr create --title "Add the agent-standards restamp job" --body-file <body>

# PR body, in ASD-STE100:
#   A pin bump leaves the install stamp behind. The wiring check then fails the next pull request.
#   This change adds the restamp job and the wiring check to CI. The job runs the installer on a
#   pin bump and commits the stamp. The org secret RESTAMP_TOKEN lets CI run on that commit.
#   See agent-standards docs/Topics/Session-Scripts.md.
PLAN
