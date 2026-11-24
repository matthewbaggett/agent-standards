#!/usr/bin/env bash
# Test for bin/ward-table.sh. Run it from anywhere:  bin/ward-table.test.sh
# The real Forgejo scripts of tools/forgejo/ run. A fake `tea` on PATH answers their `tea api`
# calls from fixtures, so the test needs no tracker. The test runs in a temporary git repo whose
# `origin` names the repo the scripts read. Needs jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "ward-table.test: jq is not installed" >&2; exit 2; }

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/fakebin" "$TMP/work"
git init -q "$TMP/work"
git -C "$TMP/work" remote add origin https://git.example.test/o/r.git

cat >"$TMP/fakebin/tea" <<'EOF'
#!/usr/bin/env bash
# Fake tea. `tea login list` names the host. `tea api [-X GET] <path>` answers from a fixture.
# It logs each path in $TEA_LOG.
if [ "$1 $2" = "login list" ]; then
    echo "test https://git.example.test git.example.test tester true"
    exit 0
fi
[ "$1" = api ] || exit 1
shift
path=""
while [ $# -gt 0 ]; do
    case "$1" in
        -X) shift 2 ;;
        *) path="$1"; shift ;;
    esac
done
path="${path#/}"
echo "$path" >>"$TEA_LOG"
issue() { # number, title, html_url path, body (JSON string)
    printf '{"number":%s,"id":%s,"title":%s,"state":"open","labels":[],"html_url":"https://git.example.test/o/r/%s","body":%s}\n' "$1" "$1" "$2" "$3" "$4"
}
pull() { # number, sha, mergeable
    printf '{"number":%s,"state":"open","draft":false,"mergeable":%s,"head":{"sha":"%s"},"html_url":"https://git.example.test/o/r/pulls/%s"}\n' "$1" "$3" "$2" "$1"
}
case "$path" in
    repos/o/r/issues/178) issue 178 '"Teach the nurse | the pipes"' issues/178 null ;;
    repos/o/r/issues/180) issue 180 '"Second bed issue"' issues/180 null ;;
    repos/o/r/issues/190) issue 190 '"Cut the branch"' issues/190 null ;;
    repos/o/r/issues/193) issue 193 '"Ready issue"' issues/193 null ;;
    repos/o/r/issues/194) issue 194 '"Clash issue"' issues/194 null ;;
    repos/o/r/issues/195) issue 195 '"Held issue"' issues/195 null ;;
    repos/o/r/issues/7) issue 7 '"Fix the thing"' pulls/7 '"Refs #178"' ;;
    repos/o/r/issues/9) issue 9 '"Ready one"' pulls/9 '"Refs #193"' ;;
    repos/o/r/issues/10) issue 10 '"Clashing one"' pulls/10 '"Closes #194"' ;;
    repos/o/r/issues/11) issue 11 '"WIP: Draft one"' pulls/11 null ;;
    repos/o/r/issues/12) issue 12 '"Held one"' pulls/12 '"Refs #195"' ;;
    repos/o/r/pulls/7) pull 7 abc true ;;
    repos/o/r/pulls/9) pull 9 grn true ;;
    repos/o/r/pulls/10) pull 10 grn false ;;
    repos/o/r/pulls/11) pull 11 grn false ;;
    repos/o/r/pulls/12) pull 12 grn true ;;
    repos/o/r/git/commits/abc) echo '{"commit":{"committer":{"date":"2026-10-19T10:00:00.000+00:00"}}}' ;;
    repos/o/r/git/commits/grn) echo '{"commit":{"committer":{"date":"2026-10-17T18:00:00Z"}}}' ;;
    repos/o/r/commits/abc/statuses\?limit=50\&page=1)
        echo '[{"id":1,"context":"a","status":"pending"},{"id":2,"context":"a","status":"success"},
               {"id":3,"context":"b","status":"success"},{"id":4,"context":"c","status":"failure"},
               {"id":5,"context":"d","status":"pending"}]' ;;
    repos/o/r/commits/grn/statuses\?limit=50\&page=1) echo '[{"id":1,"context":"a","status":"success"}]' ;;
    repos/o/r/commits/*/statuses\?limit=50\&page=*) echo '[]' ;;
    repos/o/r/pulls\?state=open\&limit=50\&page=1)
        echo '[{"number":7,"title":"Fix the thing","head":{"sha":"abc","ref":"b7"},"base":{"ref":"main"},"mergeable":true},
               {"number":9,"title":"Ready one","head":{"sha":"grn","ref":"b9"},"base":{"ref":"main"},"mergeable":true},
               {"number":10,"title":"Clashing one","head":{"sha":"grn","ref":"b10"},"base":{"ref":"main"},"mergeable":false},
               {"number":11,"title":"WIP: Draft one","head":{"sha":"grn","ref":"b11"},"base":{"ref":"main"},"mergeable":false},
               {"number":12,"title":"Held one","head":{"sha":"grn","ref":"b12"},"base":{"ref":"main"},"mergeable":true}]' ;;
    repos/o/r/pulls\?state=open\&limit=50\&page=*) echo '[]' ;;
    *) echo "fake tea: unexpected path $path" >&2; exit 1 ;;
esac
EOF
chmod +x "$TMP/fakebin/tea"

# Fake vcs binary. The pr-status, pr-list, statuses, and issue-view scripts run it. It answers `pr status <n> --pushed`,
# `pr statuses <sha>`, `pr list`, and `issue view <n>` with the rows the old Bash scripts gave from the same fixtures. It logs
# each issue read in $TEA_LOG, so the test can count the reads.
cat >"$TMP/fakebin/vcs" <<'EOF'
#!/usr/bin/env bash
status() { # number, mergeable, sha, pushed
    printf 'open\tfalse\t%s\t\tpending\t%s\thttps://git.example.test/o/r/pulls/%s\t%s\n' "$2" "$3" "$1" "$4"
}
issue() { # number, title, url path, body
    echo "repos/o/r/issues/$1" >>"$TEA_LOG"
    printf '%s\t%s\topen\t\t\t%s\thttps://git.example.test/o/r/%s\n\n%s\n' "$1" "$2" "$1" "$3" "$4"
}
case "$1 $2 $3" in
    "issue view 178") issue 178 'Teach the nurse | the pipes' issues/178 '' ;;
    "issue view 180") issue 180 'Second bed issue' issues/180 '' ;;
    "issue view 190") issue 190 'Cut the branch' issues/190 '' ;;
    "issue view 193") issue 193 'Ready issue' issues/193 '' ;;
    "issue view 194") issue 194 'Clash issue' issues/194 '' ;;
    "issue view 195") issue 195 'Held issue' issues/195 '' ;;
    "issue view 7") issue 7 'Fix the thing' pulls/7 'Refs #178' ;;
    "issue view 9") issue 9 'Ready one' pulls/9 'Refs #193' ;;
    "issue view 10") issue 10 'Clashing one' pulls/10 'Closes #194' ;;
    "issue view 11") issue 11 'WIP: Draft one' pulls/11 '' ;;
    "issue view 12") issue 12 'Held one' pulls/12 'Refs #195' ;;
    "pr status 7") status 7 true abc 2026-10-19T10:00:00Z ;;
    "pr status 9") status 9 true grn 2026-10-17T18:00:00Z ;;
    "pr status 10") status 10 false grn 2026-10-17T18:00:00Z ;;
    "pr status 11") status 11 false grn 2026-10-17T18:00:00Z ;;
    "pr status 12") status 12 true grn 2026-10-17T18:00:00Z ;;
    "pr statuses ") echo "usage: vcs pr statuses <sha> [--latest] [--description]" >&2; exit 64 ;;
    "pr statuses abc") printf 'a\tsuccess\t\nb\tsuccess\t\nc\tfailure\t\nd\tpending\t\n' ;;
    "pr statuses grn") printf 'a\tsuccess\t\n' ;;
    "pr statuses "*) ;;
    "pr list "*)
        printf '12\tHeld one\n11\tWIP: Draft one\n10\tClashing one\n9\tReady one\n7\tFix the thing\n' ;;
    *) echo "fake vcs: unexpected call $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$TMP/fakebin/vcs"

printf '1\t178,180\t7\tWaiting on CI\t4m\n2\t190\t-\tCutting the branch\t1m\n3\t178\t-\tReading\t2m\n' >"$TMP/beds.tsv"
export TEA_LOG="$TMP/tea.log"
: >"$TEA_LOG"
printf '12\tNeeds a rework\tRework onto the scripts\n' >"$TMP/holds.tsv"
export WARD_TABLE_NOW=1792411200 # 2026-10-19T12:00:00Z
out=$(cd "$TMP/work" && PATH="$TMP/fakebin:$PATH" "$REPO/bin/ward-table.sh" "$TMP/beds.tsv" "$TMP/holds.tsv" 2>&1)

pass=0 fail=0
check() { # name, fixed string that must appear
    if grep -qF -- "$2" <<<"$out"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: missing '$2'"; fi
}
check "header" "| Bed | PR | Issue | Description | Status | CI | Updated | Idle >24h |"
check "bed PR pushed 2 hours ago is not idle" "| Waiting on CI | 🟩🟩🟨🟥 2/4 | 4m | - |"
check "bed with no PR has no idle time" "| Cutting the branch | - | 1m | - |"
check "ready PR idle for 42 hours" "| ready to merge | 🟩 1/1 | - | 42h |"
check "held PR idle for 42 hours" "| on hold: Needs a rework / Rework onto the scripts | 🟩 1/1 | - | 42h |"
check "bed with a PR: PR first, then issue numbers and titles" "| 1 | [7](https://git.example.test/o/r/pulls/7) | [178](https://git.example.test/o/r/issues/178) Teach the nurse \\| the pipes; [180](https://git.example.test/o/r/issues/180) Second bed issue | Fix the thing |"
check "latest status per context" "🟩🟩🟨🟥 2/4"
check "bed without a PR" "| 2 | none yet | [190](https://git.example.test/o/r/issues/190) Cut the branch |"
check "single issue, no PR" "| 3 | none yet | [178](https://git.example.test/o/r/issues/178) Teach the nurse \\| the pipes |"
check "ready PR with no bed" "| - | [9](https://git.example.test/o/r/pulls/9) | [193](https://git.example.test/o/r/issues/193) Ready issue | Ready one | ready to merge | 🟩 1/1 |"
check "conflicted PR title" "| - | [10](https://git.example.test/o/r/pulls/10) | [194](https://git.example.test/o/r/issues/194) Clash issue | Clashing one"
check "held PR title" "| - | [12](https://git.example.test/o/r/pulls/12) | [195](https://git.example.test/o/r/issues/195) Held issue | Held one"
check "PR with no issue" "| - | [11](https://git.example.test/o/r/pulls/11) | - | WIP: Draft one"
check "conflicted PR" "| Clashing one | conflicted: conflicts with main / Resolve the conflict |"
check "draft PR" "| WIP: Draft one | draft |"
check "held PR" "| Held one | on hold: Needs a rework / Rework onto the scripts |"
if grep -qF "[7](https://git.example.test/o/r/pulls/7)" <<<"$out" && [ "$(grep -cF 'pulls/7)' <<<"$out")" -ne 1 ]; then
    fail=$((fail + 1)); echo "FAIL owned PR: PR 7 appears twice"
else
    pass=$((pass + 1))
fi

reads=$(grep -c '^repos/o/r/issues/178$' "$TEA_LOG")
if [ "$reads" -eq 1 ]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL one read for each issue: issue 178 read $reads times"
fi

# The table no longer calls the tracker itself: every read goes through a Forgejo script.
if grep -vE '^\s*#' "$REPO/bin/ward-table.sh" | grep -qE '\b(tea|fj|curl)\b'; then
    fail=$((fail + 1)); echo "FAIL no direct tool call: bin/ward-table.sh names tea, fj, or curl outside a comment"
else
    pass=$((pass + 1))
fi

echo "ward-table.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
