#!/usr/bin/env bash
# Table test for check-green-claims.sh. Each row feeds the hook a Stop event with a report text,
# and checks the verdict: "block" when the hook holds the stop, "pass" when it says nothing.
# Run it from anywhere:  hooks/check-green-claims.test.sh
#
# The tracker is a stub: a directory of fake Forgejo scripts that print canned rows. The git
# history is a small scratch repo with a main branch, a clean PR head, and a conflicting PR head.
#
# Needs jq and git with `merge-tree --write-tree` (git 2.38 or newer). It exits 2 without jq.
# shellcheck disable=SC2016
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-green-claims.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-green-claims.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- The scratch repo. ---------------------------------------------------------------------
R="$TMP/repo"
git init -q -b main "$R"
git -C "$R" config user.email t@example.test
git -C "$R" config user.name test
printf 'one\n' >"$R/f"
git -C "$R" add f && git -C "$R" commit -q -m base
git -C "$R" checkout -q -b clean
printf 'x\n' >"$R/g"
git -C "$R" add g && git -C "$R" commit -q -m clean
CLEAN=$(git -C "$R" rev-parse HEAD)
git -C "$R" checkout -q main
git -C "$R" checkout -q -b conflict
printf 'two\n' >"$R/f"
git -C "$R" commit -q -am conflict
CONFLICT=$(git -C "$R" rev-parse HEAD)
git -C "$R" checkout -q main
printf 'three\n' >"$R/f"
git -C "$R" commit -q -am main-moves
TIP=$(git -C "$R" rev-parse HEAD)
OLD=$(git -C "$R" rev-parse "$TIP~1")

# --- The stub binary. It reads its canned rows from $TMP/rows/. ---------------------------
mkdir -p "$TMP/tools" "$TMP/rows"
cat >"$TMP/tools/vcs" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
    "pr status") f="$TMP/rows/pr-\$3"; [ -r "\$f" ] || exit 1; cat "\$f" ;;
    "ci runs") cat "$TMP/rows/runs" ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$TMP/tools/vcs"
# Columns: state draft mergeable conflicted-files ci head-sha url. The files field stays empty.
pr_row() { printf 'open\tfalse\ttrue\t\t%s\t%s\thttps://x/pulls/1\n' "$1" "$2"; }
pr_row success "$CLEAN" >"$TMP/rows/pr-11"            # green, clean merge
pr_row failure "$CLEAN" >"$TMP/rows/pr-12"            # red
pr_row success "$CONFLICT" >"$TMP/rows/pr-13"         # green, conflicts with main
printf 'merged\tfalse\tfalse\t\tsuccess\t%s\thttps://x\n' "$CLEAN" >"$TMP/rows/pr-14"

pass=0 fail=0 n=0
verdict() {  # $1 = report text
    local input
    input=$(jq -cn --arg t "$1" '{stop_hook_active:false,last_assistant_message:$t}')
    GREEN_CLAIMS_VCS="$TMP/tools/vcs" GREEN_CLAIMS_REPO="$R" GREEN_CLAIMS_BASE=main \
        bash "$HOOK" <<<"$input" | jq -r '.decision // "pass"' 2>/dev/null
    return 0
}
row() {  # $1 = name, $2 = expected, $3 = text
    n=$((n + 1))
    local got
    got=$(verdict "$3")
    [ -n "$got" ] || got=pass
    if [ "$got" = "$2" ]; then pass=$((pass + 1)); else
        fail=$((fail + 1))
        echo "FAIL row $n: $1 (want $2, got $got)"
    fi
}
set_main_run() { printf '1\t9\t%s\tmain\t%s\ttitle\thttps://x/runs/9\n' "$1" "$2" >"$TMP/rows/runs"; }

# PR green claims
row "green PR on live head passes" pass "PR #11 is green at ${CLEAN:0:9}."
row "green PR with no sha passes" pass "#11 is green."
row "red PR called green blocks" block "#12 is green."
row "stale sha blocks" block "#11 is green at ${OLD:0:9}."
row "denial is no claim" pass "#12 is not green yet."
row "merged PR is no open claim" pass "#14 is green."
row "unknown number is skipped" pass "#999 is green."
row "no claim at all passes" pass "I fixed the bug and ran the tests."

# The block names the tool that watches the run.
n=$((n + 1))
out=$(GREEN_CLAIMS_VCS="$TMP/tools/vcs" GREEN_CLAIMS_REPO="$R" GREEN_CLAIMS_BASE=main \
    bash "$HOOK" <<<"$(jq -cn '{stop_hook_active:false,last_assistant_message:"#12 is green."}')")
if printf '%s' "$out" | jq -r '.reason' | grep -q 'vcs pr watch 12'; then pass=$((pass + 1)); else
    fail=$((fail + 1)); echo "FAIL row $n: a red or pending PR called green must name vcs pr watch"
fi

# Mergeable claims
row "clean merge passes" pass "#11 is mergeable."
row "conflicting merge blocks" block "#13 is mergeable."
row "conflict denial passes" pass "#13 is not mergeable, it conflicts with main."
row "green and mergeable on a clean PR passes" pass "#11 is green and mergeable."
row "green and mergeable on a conflicting PR blocks" block "#13 is green and mergeable."

# Main tip
set_main_run success "$TIP"
row "main green on tip passes" pass "Main CI: ${TIP:0:9} success"
row "main green with old sha blocks" block "main is green at ${OLD:0:9}"
set_main_run success "$OLD"
row "main run on an older sha blocks" block "main is green"
set_main_run failure "$TIP"
row "main red run called green blocks" block "main is green"
rm -f "$TMP/rows/runs"
: >"$TMP/rows/runs"
row "main with no run blocks" block "main is green"

# Hook plumbing
n=$((n + 1))
out=$(jq -cn '{stop_hook_active:true,last_assistant_message:"#12 is green."}' |
    GREEN_CLAIMS_VCS="$TMP/tools/vcs" GREEN_CLAIMS_REPO="$R" GREEN_CLAIMS_BASE=main bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: repeat stop must pass"; fi
n=$((n + 1))
out=$(printf 'not json' | GREEN_CLAIMS_VCS="$TMP/tools/vcs" bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: bad stdin must pass"; fi

echo "check-green-claims.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
