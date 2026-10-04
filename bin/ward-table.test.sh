#!/usr/bin/env bash
# Test for bin/ward-table.sh. Run it from anywhere:  bin/ward-table.test.sh
# A fake `tea` on PATH answers the three `tea api` calls, so the test needs no tracker.
# Needs jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "ward-table.test: jq is not installed" >&2; exit 2; }

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/fakebin"
cat >"$TMP/fakebin/tea" <<'EOF'
#!/usr/bin/env bash
# Fake tea: only `tea api <path>` is supported. It logs each path in $TEA_LOG.
echo "$2" >>"$TEA_LOG"
case "$2" in
    /repos/\{owner\}/\{repo\}/issues/178) echo '{"title":"Teach the nurse | the pipes"}' ;;
    /repos/\{owner\}/\{repo\}/issues/180) echo '{"title":"Second bed issue"}' ;;
    /repos/\{owner\}/\{repo\}/issues/190) echo '{"title":"Cut the branch"}' ;;
    /repos/\{owner\}/\{repo\}/issues/193) echo '{"title":"Ready issue"}' ;;
    /repos/\{owner\}/\{repo\}/issues/194) echo '{"title":"Clash issue"}' ;;
    /repos/\{owner\}/\{repo\}/issues/195) echo '{"title":"Held issue"}' ;;
    /repos/\{owner\}/\{repo\}) echo '{"html_url":"https://git.example.test/o/r"}' ;;
    /repos/\{owner\}/\{repo\}/pulls/7) echo '{"title":"Fix the thing","head":{"sha":"abc"}}' ;;
    /repos/\{owner\}/\{repo\}/commits/abc/statuses)
        echo '[{"id":1,"context":"a","status":"pending"},{"id":2,"context":"a","status":"success"},
               {"id":3,"context":"b","status":"success"},{"id":4,"context":"c","status":"failure"},
               {"id":5,"context":"d","status":"pending"}]' ;;
    /repos/\{owner\}/\{repo\}/commits/grn/statuses) echo '[{"id":1,"context":"a","status":"success"}]' ;;
    /repos/\{owner\}/\{repo\}/pulls\?state=open*)
        echo '[{"number":7,"title":"Fix the thing","head":{"sha":"abc"},"mergeable":true,"body":"Refs #178"},
               {"number":9,"title":"Ready one","head":{"sha":"grn"},"mergeable":true,"body":"Refs #193"},
               {"number":10,"title":"Clashing one","head":{"sha":"grn"},"mergeable":false,"body":"Closes #194"},
               {"number":11,"title":"WIP: Draft one","head":{"sha":"grn"},"mergeable":false,"body":null},
               {"number":12,"title":"Held one","head":{"sha":"grn"},"mergeable":true,"body":"Refs #195"}]' ;;
    *) echo "fake tea: unexpected path $2" >&2; exit 1 ;;
esac
EOF
chmod +x "$TMP/fakebin/tea"

printf '1\t178,180\t7\tWaiting on CI\t4m\n2\t190\t-\tCutting the branch\t1m\n3\t178\t-\tReading\t2m\n' >"$TMP/beds.tsv"
export TEA_LOG="$TMP/tea.log"
: >"$TEA_LOG"
printf '12\tNeeds a rework\tRework onto the scripts\n' >"$TMP/holds.tsv"
out=$(PATH="$TMP/fakebin:$PATH" "$REPO/bin/ward-table.sh" "$TMP/beds.tsv" "$TMP/holds.tsv" 2>&1)

pass=0 fail=0
check() { # name, fixed string that must appear
    if grep -qF -- "$2" <<<"$out"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: missing '$2'"; fi
}
check "header" "| Bed | PR | Issue | Description | Status | CI | Updated |"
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

reads=$(grep -c 'issues/178$' "$TEA_LOG")
if [ "$reads" -eq 1 ]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL one read for each issue: issue 178 read $reads times"
fi

echo "ward-table.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
