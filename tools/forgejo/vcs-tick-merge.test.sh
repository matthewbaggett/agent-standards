#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-tick-merge.sh. It swaps the three sibling scripts in the
# temporary copy for stubs, and gives the checkout a real local origin. See forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-tick-merge.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools
unset VCS_TOKEN VCS_BIN

S=forgejo-tick-merge.sh
T="$FT_TREE/tools/forgejo"
mkdir -p "$FT_WORK/pr"

# A local origin, so `git fetch origin main` and `merge-base` are real.
O="$FT_WORK/origin.git"
git init -q --bare -b main "$O"
R="$FT_WORK/repo"
git -C "$R" config user.email t@example.com
git -C "$R" config user.name t
git -C "$R" commit -q --allow-empty -m base
git -C "$R" remote set-url origin "$O"
git -C "$R" push -q origin main
BASE="$(git -C "$R" rev-parse HEAD)"
git -C "$R" commit -q --allow-empty -m feature
FEATURE="$(git -C "$R" rev-parse HEAD)"
git -C "$R" reset -q --hard "$BASE"

# The stubs. list.tsv holds `n<TAB>title<TAB>head<TAB>base`. status.<n> holds the status row. The
# merge stub logs its call, then acts by merge.mode: land (push the feature commit), noland, fail.
cat >"$T/vcs-pr-list.sh" <<'STUB'
#!/usr/bin/env bash
echo list >>"$FT_WORK/pr/list.calls"
cat "$FT_WORK/pr/list.tsv"
STUB
cat >"$T/vcs-pr-status.sh" <<'STUB'
#!/usr/bin/env bash
cat "$FT_WORK/pr/status.$1"
STUB
cat >"$T/vcs-pr.sh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$FT_WORK/pr/merge.calls"
case "$(cat "$FT_WORK/pr/merge.mode")" in
  land) git -C "$FT_WORK/repo" push -q origin "$(git -C "$FT_WORK/repo" rev-parse feat)":refs/heads/main ;;
  noland) ;;
  fail) exit 1 ;;
esac
STUB
chmod +x "$T"/vcs-pr-list.sh "$T"/vcs-pr-status.sh "$T"/vcs-pr.sh
git -C "$R" branch feat "$FEATURE"
git -C "$R" push -q origin feat

# world <n> <base> <state> <draft> <mergeable> <ci> [mode]: a one-PR world, with main reset.
world() {
  : >"$FT_WORK/pr/list.calls"
  : >"$FT_WORK/pr/merge.calls"
  printf '%s\tt\tf/x\t%s\n' "$1" "$2" >"$FT_WORK/pr/list.tsv"
  printf '%s\t%s\t%s\t\t%s\t%s\thttps://x\n' "$3" "$4" "$5" "$6" "$FEATURE" >"$FT_WORK/pr/status.$1"
  printf '%s' "${7:-land}" >"$FT_WORK/pr/merge.mode"
  git --git-dir="$O" update-ref refs/heads/main "$BASE"
}
merges() { wc -l <"$FT_WORK/pr/merge.calls" | tr -d ' '; }

world 7 main open false true success land
ft_run "green PR merges and lands" "$S"
ft_eq "exit" "$FT_RC" 0
ft_eq "MERGED" "$FT_OUT" "MERGED 7 $FEATURE"
ft_eq "one merge call" "$(merges)" 1
ft_eq "list read once" "$(wc -l <"$FT_WORK/pr/list.calls" | tr -d ' ')" 1

world 7 main open false true success noland
ft_run "merge ok but not landed" "$S"
ft_eq "line" "$FT_OUT" "MERGED-BUT-NOT-LANDED 7 $FEATURE"

world 7 main open false true success fail
ft_run "merge fails" "$S"
ft_eq "line" "$FT_OUT" "MERGE-FAILED 7 $FEATURE"

world 7 main open false true success fail
git --git-dir="$O" update-ref refs/heads/main "$FEATURE"
ft_run "merge call fails but head is on main" "$S"
ft_eq "line" "$FT_OUT" "MERGED 7 $FEATURE"

world 7 main open false true success land
ft_run "dry run" "$S" --dry-run
ft_eq "line" "$FT_OUT" "WOULD-MERGE 7 $FEATURE"
ft_eq "no merge call" "$(merges)" 0

world 7 main open false true failure
ft_run "red" "$S"
ft_eq "line" "$FT_OUT" "RED 7 $FEATURE"
ft_eq "no merge call" "$(merges)" 0

world 7 main open false false success
ft_run "not mergeable" "$S"
ft_eq "line" "$FT_OUT" "NOT-MERGEABLE 7 $FEATURE ci=success"

world 7 main open true false success
ft_run "draft green" "$S"
ft_eq "line" "$FT_OUT" "DRAFT-GREEN 7 $FEATURE"
world 7 main open true false failure
ft_run "draft red" "$S"
ft_eq "line" "$FT_OUT" "DRAFT-RED 7 $FEATURE"
ft_eq "no merge call" "$(merges)" 0

world 7 main open false true pending
ft_run "pending is quiet" "$S"
ft_eq "line" "$FT_OUT" "QUIET"
world 7 develop open false true success
ft_run "non-main base is quiet" "$S"
ft_eq "line" "$FT_OUT" "QUIET"
ft_eq "no merge call" "$(merges)" 0
world 7 main merged false false success
ft_run "not open is quiet" "$S"
ft_eq "line" "$FT_OUT" "QUIET"

: >"$FT_WORK/pr/list.tsv"
ft_run "no PRs" "$S"
ft_eq "line" "$FT_OUT" "QUIET"

ft_run "bad flag" "$S" --nope
ft_eq "usage exit" "$FT_RC" 64

# === the binary does the job ====================================================
# With `vcs` and $VCS_TOKEN present, the script hands the call to `vcs pr tick`. A stub stands in.
cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
exit 3
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub" VCS_TOKEN=stub-token
ft_run "binary takes the call" "$S" --dry-run
ft_eq "stub exit passes through" "$FT_RC" 3
ft_has "args reach the binary" "$FT_OUT" "stub: pr tick --dry-run"
unset VCS_TOKEN
ft_run "no token falls back to the Bash body" "$S" --dry-run
ft_lacks "stub not called" "$FT_OUT" "stub:"
unset VCS_BIN

ft_summary
