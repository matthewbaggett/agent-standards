#!/usr/bin/env bash
# Test table for the scripts that hand their job to the `vcs` binary: the seven read scripts
# (vcs-pr-list.sh, vcs-pr-status.sh, vcs-issue-list.sh, vcs-ci-runs.sh, vcs-ci-jobs.sh,
# vcs-ci-log.sh, vcs-ci-failed.sh) and vcs-label.sh, vcs-milestone.sh, and vcs-time.sh. A stub stands in for the binary. The binary has its own Go tests.
#
# Usage: tools/forgejo/vcs-bin-wrappers.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools

cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub"

# The script, the words it gives the binary, and the arguments of the call.
check() {
  local script="$1" words="$2"
  shift 2
  ft_run "$script hands the call to the binary" "$script" "$@"
  ft_eq "$script exit 0" "$FT_RC" 0
  ft_eq "$script arguments pass through" "$FT_OUT" "stub: $words $*"
  STUB_EXIT=3 ft_run "$script passes the exit code" "$script" "$@"
  ft_eq "$script exit 3" "$FT_RC" 3
}

check vcs-pr-status.sh "pr status" 12 --pushed --repo o/r
check vcs-issue-list.sh "issue list" --state all --query "retry loop" --limit 5 --repo o/r
check vcs-ci-runs.sh "ci runs" --branch main --status failure --limit 3 --repo o/r
check vcs-ci-jobs.sh "ci jobs" 77 --repo o/r
check vcs-ci-log.sh "ci log" 901 --tail 20 --repo o/r
check vcs-ci-failed.sh "ci failed" 12 --repo o/r
check vcs-pr-list.sh "pr list" --state open --ci --milestone v1 --limit 4 --repo o/r

# The three scripts that take the verb as their first argument.
checkv() { # checkv <script> <noun> <verb> [argument]...
  local script="$1" noun="$2" verb="$3"
  shift 3
  ft_run "$script $verb hands the call to the binary" "$script" "$verb" "$@"
  ft_eq "$script $verb exit 0" "$FT_RC" 0
  ft_eq "$script $verb arguments pass through" "$FT_OUT" "stub: $noun $verb $*"
  STUB_EXIT=65 ft_run "$script $verb passes the exit code" "$script" "$verb" "$@"
  ft_eq "$script $verb exit 65" "$FT_RC" 65
}
checkv vcs-label.sh label list --repo o/r
checkv vcs-label.sh label create bug ff0000 --desc "A defect" --repo o/r
checkv vcs-label.sh label rename 12 defect --repo o/r
checkv vcs-milestone.sh milestone list --state all --repo o/r
checkv vcs-milestone.sh milestone view v1 --repo o/r
checkv vcs-milestone.sh milestone create v2 --due 2027-01-31 --desc "The next release" --repo o/r
checkv vcs-time.sh time add 7 1h25m --repo o/r
checkv vcs-time.sh time list 7 --mine --repo o/r
checkv vcs-time.sh time total --repo o/r
checkv vcs-comment.sh comment list 14 --repo o/r
checkv vcs-comment.sh comment edit 501 --body-file body.md --trace pr-patrol:3 --repo o/r
checkv vcs-comment.sh comment delete 501 --repo o/r

# The old trace variable reaches the binary as $VCS_TRACE. An existing $VCS_TRACE wins.
cat >"$FT_WORK/vcs-env-stub" <<'STUB'
#!/usr/bin/env bash
echo "trace=${VCS_TRACE:-}"
STUB
chmod +x "$FT_WORK/vcs-env-stub"
VCS_BIN="$FT_WORK/vcs-env-stub" FORGEJO_TRACE=old:1 ft_run "FORGEJO_TRACE fills VCS_TRACE" vcs-comment.sh list 14
ft_eq "old variable passes" "$FT_OUT" "trace=old:1"
VCS_BIN="$FT_WORK/vcs-env-stub" VCS_TRACE=new:2 FORGEJO_TRACE=old:1 ft_run "VCS_TRACE wins" vcs-comment.sh list 14
ft_eq "new variable wins" "$FT_OUT" "trace=new:2"
ft_run "a call with no verb reaches the binary" vcs-label.sh
ft_eq "no verb" "$FT_OUT" "stub: label "

# A repeated --label becomes one list, in the order given.
ft_run "pr list folds repeated labels" vcs-pr-list.sh --label bug --label urgent --state all --repo o/r
ft_eq "labels joined" "$FT_OUT" "stub: pr list --state all --repo o/r --label bug,urgent"
ft_run "issue list folds repeated labels" vcs-issue-list.sh --label a --label b --label c
ft_eq "three labels joined" "$FT_OUT" "stub: issue list --label a,b,c"
ft_run "one label stays one label" vcs-issue-list.sh --label solo
ft_eq "one label" "$FT_OUT" "stub: issue list --label solo"

export VCS_BIN="$FT_WORK/missing"
for s in vcs-pr-list.sh vcs-pr-status.sh vcs-issue-list.sh vcs-ci-runs.sh vcs-ci-jobs.sh vcs-ci-log.sh vcs-ci-failed.sh vcs-label.sh vcs-milestone.sh vcs-time.sh vcs-comment.sh; do
  ft_run "$s without the binary" "$s" 1
  ft_eq "$s exit 69" "$FT_RC" 69
  ft_has "$s names the binary" "$FT_ERR" "the vcs binary is missing"
done

ft_summary
