#!/usr/bin/env bash
# Test table for the scripts that hand their job to the `vcs` binary: the nine read scripts
# (vcs-pr-list.sh, vcs-pr-status.sh, vcs-issue-list.sh, vcs-issue-view.sh, vcs-ci-runs.sh,
# vcs-ci-jobs.sh, vcs-ci-log.sh, vcs-ci-failed.sh, watch-pr.sh, vcs-statuses.sh, vcs-issue-timeline.sh, vcs-issue-new.sh, vcs-stopwatch.sh, vcs-runners.sh, vcs-pr-bind.sh, vcs-workflow.sh, vcs-secret.sh, vcs-package.sh, vcs-protection.sh) and vcs-label.sh, vcs-milestone.sh, vcs-time.sh, vcs-branch.sh, vcs-merge.sh, vcs-rebase.sh, vcs-commit.sh, and vcs-push.sh. A stub stands in for the binary. The binary has its own Go tests.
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
check vcs-issue-view.sh "issue view" 7 --repo o/r
check watch-pr.sh "pr watch" 7 --interval 5 --timeout 60 --remote origin --repo o/r
check watch-pr.sh "pr watch" 7 --status
check vcs-statuses.sh "pr statuses" abc1234 --latest --description --repo o/r
# A binary from before v0.0.7 has no `pr statuses`. The script keeps its old path then.
cat >"$FT_WORK/vcs-old" <<'OLD'
#!/usr/bin/env bash
echo 'vcs: no verb "pr" "statuses"' >&2
exit 64
OLD
chmod +x "$FT_WORK/vcs-old"
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old path" vcs-statuses.sh abc1234 --repo o/r
ft_lacks "old binary is not run as the verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error" "$FT_ERR" "the vcs binary is missing"
ft_eq "old binary reaches the old tool check (69, no tool)" "$FT_RC" 69
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old timeline path" vcs-issue-timeline.sh 14 --repo o/r
ft_lacks "old binary does not run the timeline verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on the timeline" "$FT_ERR" "the vcs binary is missing"
ft_eq "old binary reaches the old timeline tool check" "$FT_RC" 69

VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old newer path" vcs-issue-new.sh 5 --repo o/r
ft_lacks "old binary does not run the newer verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on newer" "$FT_ERR" "the vcs binary is missing"
ft_eq "old binary reaches the old newer tool check" "$FT_RC" 69

VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old stopwatch path" vcs-stopwatch.sh --check
ft_lacks "old binary does not run the stopwatch verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on the stopwatch" "$FT_ERR" "the vcs binary is missing"
ft_eq "old binary reaches the old stopwatch tool check" "$FT_RC" 69

check vcs-stopwatch.sh "stopwatch list" --check
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old secret path" vcs-secret.sh list --repo o/r
ft_lacks "old binary does not run the secret verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on secret" "$FT_ERR" "the vcs binary is missing"
check vcs-secret.sh "secret" list --repo o/r
check vcs-secret.sh "secret" set TOKEN_X --from-env FAKE_VAR --repo o/r
check vcs-secret.sh "secret" delete TOKEN_X --repo o/r
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old bind path" vcs-pr-bind.sh 7 --repo o/r
ft_lacks "old binary does not run the bind verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on bind" "$FT_ERR" "the vcs binary is missing"
check vcs-pr-bind.sh "pr bind" 7 --repo o/r
check vcs-pr-bind.sh "pr bind" --branch feature/x --repo o/r
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old runners path" vcs-runners.sh
ft_lacks "old binary does not run the runners verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on runners" "$FT_ERR" "the vcs binary is missing"
check vcs-runners.sh "runners list" --repo o/r
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old workflow path" vcs-workflow.sh dispatch a.yml --ref main
ft_lacks "old binary does not run the workflow verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on workflow" "$FT_ERR" "the vcs binary is missing"
check vcs-workflow.sh "workflow" dispatch a.yml --ref main --repo o/r
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old package path" vcs-package.sh list tool
ft_lacks "old binary does not run the package verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on package" "$FT_ERR" "the vcs binary is missing"
check vcs-package.sh "package" list tool --stale-days 10 --repo o/r
check vcs-package.sh "package" upload tool 1.2 f.tgz --dry-run --repo o/r
check vcs-package.sh "package" delete tool 1.0 --allow-newest --repo o/r
VCS_BIN="$FT_WORK/vcs-old" ft_run "old binary keeps the old protection path" vcs-protection.sh main
ft_lacks "old binary does not run the protection verb" "$FT_OUT$FT_ERR" "stub:"
ft_lacks "old binary gives no missing-binary error on protection" "$FT_ERR" "the vcs binary is missing"
check vcs-protection.sh "protection list" main --repo o/r
check vcs-issue-timeline.sh "issue timeline" 14 --repo o/r
check vcs-issue-new.sh "issue newer" 5 --state all --kind any --repo o/r
ft_run "issue-new --top runs the top verb" vcs-issue-new.sh --top --repo o/r
ft_eq "issue-new --top arguments" "$FT_OUT" "stub: issue top --repo o/r"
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
check vcs-branch.sh "git branch" create fix/x main
check vcs-branch.sh "git branch" rename --remote fix/old fix/new
check vcs-branch.sh "git branch" delete fix/old --remote --force
check vcs-branch.sh "git branch" -C /tmp/r list
check vcs-merge.sh "git merge" -m "Merge main into the branch" origin/main
check vcs-merge.sh "git merge" --abort
check vcs-merge.sh "git merge" -C /tmp/r --continue
check vcs-commit.sh "git commit" -m "Add a line"
check vcs-commit.sh "git commit" -C /tmp/r -F /tmp/msg.txt
check vcs-commit.sh "git commit" --amend --no-edit
check vcs-push.sh "git push" -u origin fix/x
check vcs-push.sh "git push" -C /tmp/r origin fix/x
check vcs-rebase.sh "git rebase" main
check vcs-rebase.sh "git rebase" --continue
check vcs-rebase.sh "git rebase" -C /tmp/r --abort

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

# vcs-issue.sh: create and comment pass the binary output through. The other verbs print `ok`.
checkv vcs-issue.sh issue create "New title" --body-file body.md --repo o/r
ft_run "issue comment maps to comment add" vcs-issue.sh comment 7 --body-file body.md --repo o/r
ft_eq "comment add" "$FT_OUT" "stub: comment add 7 --body-file body.md --repo o/r"
STUB_EXIT=65 ft_run "issue comment passes the exit code" vcs-issue.sh comment 7 --body-file body.md
ft_eq "comment exit 65" "$FT_RC" 65
# A verb that prints `ok` hides the row of the binary. This stub logs its arguments and prints a
# row like the real binary does, so the test can tell a dropped row from a kept one.
cat >"$FT_WORK/vcs-ok-stub" <<'STUB'
#!/usr/bin/env bash
echo "$*" >"$FT_ARGS_LOG"
printf 'edited\t7\n'
echo "vcs: next: a hint" >&2
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$FT_WORK/vcs-ok-stub"
export FT_ARGS_LOG="$FT_WORK/args.log"

# checkok <script> <words the binary gets> <argument>...: the script prints only `ok`.
checkok() {
  local script="$1" words="$2"
  shift 2
  VCS_BIN="$FT_WORK/vcs-ok-stub" ft_run "$script $* prints ok" "$script" "$@"
  ft_eq "$script $* exit 0" "$FT_RC" 0
  ft_eq "$script $* prints ok only" "$FT_OUT" "ok"
  ft_eq "$script $* binary arguments" "$(cat "$FT_ARGS_LOG")" "$words"
  ft_has "$script $* keeps the hint on stderr" "$FT_ERR" "vcs: next: a hint"
  VCS_BIN="$FT_WORK/vcs-ok-stub" STUB_EXIT=1 ft_run "$script $* failure" "$script" "$@"
  ft_eq "$script $* exit 1" "$FT_RC" 1
  ft_eq "$script $* prints no ok on failure" "$FT_OUT" ""
}
checkok vcs-issue.sh "issue edit 7 --title New --milestone v1 --body-file body.md --repo o/r" edit 7 --title New --milestone v1 --body-file body.md --repo o/r
checkok vcs-issue.sh "issue edit 7 --repo o/r --state closed" close 7 --repo o/r
checkok vcs-issue.sh "issue edit 7 --repo o/r --add-label bug,urgent --rm-label wip" label 7 --add bug --add urgent --rm wip --repo o/r
checkok vcs-issue.sh "issue edit 7 --rm-label wip" label 7 --rm wip
ft_run "issue with no verb" vcs-issue.sh
ft_eq "no verb exit 64" "$FT_RC" 64
ft_run "issue with an unknown verb" vcs-issue.sh nope 7
ft_eq "unknown verb exit 64" "$FT_RC" 64
ft_run "issue create takes --add from no one" vcs-issue.sh create T --add x
ft_eq "--add only with label" "$FT_RC" 64
VCS_BIN="$FT_WORK/vcs-env-stub" ft_run "--trace reaches the binary" vcs-issue.sh comment 7 --body-file b --trace pr-patrol:3
ft_eq "trace from the flag" "$FT_OUT" "trace=pr-patrol:3"
VCS_BIN="$FT_WORK/vcs-env-stub" FORGEJO_TRACE=old:1 ft_run "FORGEJO_TRACE fills the trace" vcs-issue.sh comment 7 --body-file b
ft_eq "trace from the old variable" "$FT_OUT" "trace=old:1"

# vcs-pr.sh: create, comment, and rebase pass the row through. The other verbs print `ok`.
ft_run "pr create with a head" vcs-pr.sh create "A title" --body-file body.md --head feature/x --base main --draft --repo o/r
ft_eq "create words" "$FT_OUT" "stub: pr create A title --body-file body.md --base main --draft --repo o/r --head feature/x"
git -C "$FT_WORK/repo" symbolic-ref HEAD refs/heads/fix/current
ft_run "pr create takes the current branch" vcs-pr.sh create "A title" --body-file body.md
ft_eq "head from the branch" "$FT_OUT" "stub: pr create A title --body-file body.md --head fix/current"
git -C "$FT_WORK/repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
git -C "$FT_WORK/repo" checkout -q --detach
ft_run "pr create with no branch and no head" vcs-pr.sh create "A title" --body-file body.md
ft_eq "no head exit 64" "$FT_RC" 64
STUB_EXIT=65 ft_run "pr create passes the exit code" vcs-pr.sh create "A title" --body-file body.md --head feature/x
ft_eq "create exit 65" "$FT_RC" 65
ft_run "pr head only for create" vcs-pr.sh edit 7 --head feature/x
ft_eq "edit --head exit 64" "$FT_RC" 64
ft_run "pr comment maps to comment add" vcs-pr.sh comment 7 --body-file body.md --repo o/r
ft_eq "pr comment words" "$FT_OUT" "stub: comment add 7 --body-file body.md --repo o/r"
ft_run "pr rebase passes the row" vcs-pr.sh rebase 21 --repo o/r
ft_eq "pr rebase words" "$FT_OUT" "stub: pr rebase 21 --repo o/r"
STUB_EXIT=1 ft_run "pr rebase passes the exit code" vcs-pr.sh rebase 21
ft_eq "rebase exit 1" "$FT_RC" 1
checkok vcs-pr.sh "pr edit 7 --title New --body-file body.md --base feature/y --repo o/r" edit 7 --title New --body-file body.md --base feature/y --repo o/r
checkok vcs-pr.sh "pr ready 7 --repo o/r" ready 7 --repo o/r
checkok vcs-pr.sh "pr draft 7" draft 7
checkok vcs-pr.sh "pr close 7" close 7
checkok vcs-pr.sh "pr merge 7 --method squash --delete-branch --repo o/r" merge 7 --method squash --delete-branch --repo o/r
VCS_BIN="$FT_WORK/vcs-env-stub" ft_run "pr --trace reaches the binary" vcs-pr.sh comment 7 --body-file b --trace issue-triage:2
ft_eq "pr trace from the flag" "$FT_OUT" "trace=issue-triage:2"
ft_run "pr with no verb" vcs-pr.sh
ft_eq "pr no verb exit 64" "$FT_RC" 64
ft_run "pr with an unknown verb" vcs-pr.sh nope 7
ft_eq "pr unknown verb exit 64" "$FT_RC" 64

export VCS_BIN="$FT_WORK/missing"
for s in watch-pr.sh vcs-pr-list.sh vcs-pr-status.sh vcs-issue-list.sh vcs-issue-view.sh vcs-ci-runs.sh vcs-ci-jobs.sh vcs-ci-log.sh vcs-ci-failed.sh vcs-label.sh vcs-milestone.sh vcs-time.sh vcs-comment.sh; do
  ft_run "$s without the binary" "$s" 1
  ft_eq "$s exit 69" "$FT_RC" 69
  ft_has "$s names the binary" "$FT_ERR" "the vcs binary is missing"
done
for v in create edit label close comment; do
  ft_run "vcs-issue.sh $v without the binary" vcs-issue.sh "$v" 1
  ft_eq "vcs-issue.sh $v exit 69" "$FT_RC" 69
  ft_has "vcs-issue.sh $v names the binary" "$FT_ERR" "the vcs binary is missing"
done
for v in create edit ready draft close merge comment rebase; do
  if [ "$v" = create ]; then extra="--head feature/x"; else extra=""; fi
  # shellcheck disable=SC2086
  ft_run "vcs-pr.sh $v without the binary" vcs-pr.sh "$v" 1 $extra
  ft_eq "vcs-pr.sh $v exit 69" "$FT_RC" 69
  ft_has "vcs-pr.sh $v names the binary" "$FT_ERR" "the vcs binary is missing"
done

ft_summary
