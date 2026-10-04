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
# Fake tea: only `tea api <path>` is supported.
case "$2" in
    /repos/\{owner\}/\{repo\}) echo '{"html_url":"https://git.example.test/o/r"}' ;;
    /repos/\{owner\}/\{repo\}/pulls/7) echo '{"title":"Fix the thing","head":{"sha":"abc"}}' ;;
    /repos/\{owner\}/\{repo\}/commits/abc/statuses)
        echo '[{"id":1,"context":"a","status":"pending"},{"id":2,"context":"a","status":"success"},
               {"id":3,"context":"b","status":"success"},{"id":4,"context":"c","status":"failure"},
               {"id":5,"context":"d","status":"pending"}]' ;;
    *) echo "fake tea: unexpected path $2" >&2; exit 1 ;;
esac
EOF
chmod +x "$TMP/fakebin/tea"

printf '1\t178,180\t7\tWaiting on CI\t4m\n2\t190\t-\tCutting the branch\t1m\n' >"$TMP/beds.tsv"
out=$(PATH="$TMP/fakebin:$PATH" "$REPO/bin/ward-table.sh" "$TMP/beds.tsv" 2>&1)

pass=0 fail=0
check() { # name, fixed string that must appear
    if grep -qF -- "$2" <<<"$out"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: missing '$2'"; fi
}
check "header" "| Bed | Issue | PR | Description | Status | CI | Updated |"
check "issue links" "[178](https://git.example.test/o/r/issues/178) [180](https://git.example.test/o/r/issues/180)"
check "pr link and title" "[7](https://git.example.test/o/r/pulls/7) | Fix the thing"
check "latest status per context" "🟩🟩🟨🟥 2/4"
check "bed without a PR" "| 2 | [190](https://git.example.test/o/r/issues/190) | none |"

echo "ward-table.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
