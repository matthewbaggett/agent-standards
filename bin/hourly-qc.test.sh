#!/usr/bin/env bash
# Test for bin/hourly-qc.sh. A stub `vcs` binary feeds it each case. Run it from anywhere:
#   bin/hourly-qc.test.sh
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
Q=$REPO/bin/hourly-qc.sh
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
unset AGENT_STANDARDS_STATE_FILE CLAUDE_PROJECT_DIR
export AGENT_STANDARDS_STATE_FILE=$TMP/state.yml
export HOURLY_QC_TOOLS=$TMP/tools
mkdir -p "$HOURLY_QC_TOOLS"
# The stub binary hands each `vcs <noun> <verb>` to the stub of that name in $HOURLY_QC_TOOLS.
cat >"$TMP/vcs" <<STUB
#!/usr/bin/env bash
exec "$HOURLY_QC_TOOLS/\$1-\$2" "\$@"
STUB
chmod +x "$TMP/vcs"
export VCS_BIN=$TMP/vcs

export HOURLY_QC_SWEEP=$TMP/no-sweep   # a missing file skips check 5

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# stub <noun-verb> <exit> <stdout>: a stub command that prints the text and exits with the code.
stub() {
    printf '#!/usr/bin/env bash\nprintf "%%b" %q\nexit %s\n' "$3" "$2" >"$HOURLY_QC_TOOLS/$1"
    chmod +x "$HOURLY_QC_TOOLS/$1"
}
green() {
    stub ci-runs 0 '9\t4\tsuccess\tmain\tabc\tt\thttps://x/runs/4\n'
    stub pr-list 0 '5\ttitle\th\tmain\ttrue\tsuccess\t\t\n'
    stub runners-list 0 '1\tr1\tidle\tl\tu\tv\n'
}

green
out=$("$Q"); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "hourly-qc: ok" ]; expect "green: one ok line, exit 0" $?

stub ci-runs 0 '9\t4\tfailure\tmain\tabc\tt\thttps://x/runs/4\n'
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'CI on main is red: https://x/runs/4' <<<"$out"; expect "red main: a finding with the run link" $?

green
stub ci-runs 0 '9\t4\trunning\tmain\tabc\tt\thttps://x/runs/4\n'
"$Q" >/dev/null; expect "a running main is not a finding" $?

green
stub pr-list 0 '5\tt\th\tmain\ttrue\tfailure\t\t\n6\tt\th\tmain\tfalse\tsuccess\t\t\n'
out=$("$Q"); rc=$?
[ "$rc" -eq 0 ] && grep -q 'pull request 5 has a red CI' <<<"$out" && grep -q 'pull request 6 has a merge conflict' <<<"$out"; expect "prs: a red CI and a conflict show, exit 0" $?
! grep -q 'hourly-qc: ok' <<<"$out"; expect "prs: a run with findings prints no ok line" $?

stub ci-runs 0 '9\t4\tfailure\tmain\tabc\tt\thttps://x/runs/4\n'
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'CI on main is red' <<<"$out" && grep -q 'pull request 5 has a red CI' <<<"$out"; expect "prs: another finding still fails, and both show" $?

green
stub pr-list 1 ''
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'could not list the open pull requests' <<<"$out"; expect "prs: a failed list call fails the run" $?

green
stub runners-list 0 '1\tr1\toffline\tl\tu\tv\n'
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'no CI runner' <<<"$out"; expect "runners: all offline is a finding" $?

green
stub runners-list 77 ''
"$Q" >/dev/null; expect "runners: exit 77 skips the check" $?

green
stub ci-runs 1 ''
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'could not read the CI runs' <<<"$out"; expect "a failed call is a finding" $?

green
printf '#!/usr/bin/env bash\necho "vcs: the binary is broken" >&2\nexit 1\n' >"$HOURLY_QC_TOOLS/ci-runs"
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'could not read the CI runs of main: vcs: the binary is broken' <<<"$out"; expect "a failed call names its first line of stderr" $?

green
"$REPO/bin/project-state.sh" set checklist.daily.lock_until 2020-01-01T00:00:00Z
out=$("$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'checklist.daily.lock_until ran out' <<<"$out"; expect "locks: an expired lock that stays is a finding" $?
"$REPO/bin/project-state.sh" claim checklist.daily.lock_until 600
"$Q" >/dev/null; expect "locks: a live lock is not a finding" $?

# Check 5: a consumer without the restamp job.
green
printf '#!/usr/bin/env bash\nprintf "repo\\n"\nprintf "o/app\\ta\\t0\\tok\\t0\\tok\\tmissing\\tnone\\tincomplete\\n"\nexit 1\n' >"$TMP/sweep-gap"
chmod +x "$TMP/sweep-gap"
out=$(HOURLY_QC_SWEEP="$TMP/sweep-gap" "$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'consumer o/app lacks the restamp job (restamp=missing, ci=none)' <<<"$out"; expect "consumers: a gap is a finding" $?
printf '#!/usr/bin/env bash\nprintf "repo\\n"\nexit 0\n' >"$TMP/sweep-ok"
chmod +x "$TMP/sweep-ok"
HOURLY_QC_SWEEP="$TMP/sweep-ok" "$Q" >/dev/null; expect "consumers: no gap is no finding" $?
printf '#!/usr/bin/env bash\nexit 1\n' >"$TMP/sweep-fail"
chmod +x "$TMP/sweep-fail"
out=$(HOURLY_QC_SWEEP="$TMP/sweep-fail" "$Q"); grep -q 'could not sweep the consumers' <<<"$out"; expect "consumers: a failed sweep is a finding" $?

# A consumer that the token can't read shows in one line. It does not fail the run.
row='?\\t?\\t?\\t?\\t?\\t?\\t?\\tunreadable\\t0\\n'
printf '#!/usr/bin/env bash\nprintf "repo\\n"\nprintf "o/one\\t%s"\nprintf "o/two\\t%s"\nexit 1\n' "$row" "$row" >"$TMP/sweep-unread"
chmod +x "$TMP/sweep-unread"
out=$(HOURLY_QC_SWEEP="$TMP/sweep-unread" "$Q"); rc=$?
[ "$rc" -eq 0 ] && grep -q 'could not read 2 consumers, so their restamp job is unchecked: o/one, o/two$' <<<"$out"; expect "consumers: unreadable ones show, exit 0" $?
! grep -q 'hourly-qc: ok\|lacks the restamp job' <<<"$out"; expect "consumers: unreadable is neither ok nor a gap" $?
printf '#!/usr/bin/env bash\nprintf "repo\\n"\nprintf "o/one\\t%s"\nprintf "o/app\\ta\\t0\\tok\\t0\\tok\\tmissing\\tnone\\tincomplete\\t0\\n"\nexit 1\n' "$row" >"$TMP/sweep-mixed"
chmod +x "$TMP/sweep-mixed"
out=$(HOURLY_QC_SWEEP="$TMP/sweep-mixed" "$Q"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'consumer o/app lacks' <<<"$out" && grep -q 'could not read 1 consumers, so their restamp job is unchecked: o/one$' <<<"$out"; expect "consumers: a gap still fails beside an unreadable one" $?

# The sweep reads with the consumer token when the runner has one.
# shellcheck disable=SC2016  # the stub expands it, not this test
printf '#!/usr/bin/env bash\necho "${VCS_TOKEN:-none}" >"%s"\nprintf "repo\\n"\n' "$TMP/sweep-token" >"$TMP/sweep-env"
chmod +x "$TMP/sweep-env"
HOURLY_QC_SWEEP="$TMP/sweep-env" VCS_TOKEN=job CONSUMER_READ_TOKEN=reader "$Q" >/dev/null
[ "$(cat "$TMP/sweep-token")" = reader ]; expect "consumers: the sweep gets CONSUMER_READ_TOKEN" $?
HOURLY_QC_SWEEP="$TMP/sweep-env" VCS_TOKEN=job CONSUMER_READ_TOKEN='' "$Q" >/dev/null
[ "$(cat "$TMP/sweep-token")" = job ]; expect "consumers: without it the sweep keeps VCS_TOKEN" $?

"$Q" --bad 2>/dev/null; [ $? -eq 2 ]; expect "usage: a bad flag exits 2" $?

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
