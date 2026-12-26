#!/usr/bin/env bash
# Table test for check-red-check.sh. Each row builds a fake `vcs` binary, feeds the hook a
# Stop event, and checks the verdict: "block" when the hook holds the stop, "pass" when it says
# nothing, "notice" when it lets the stop pass and prints one line.
# Run it from anywhere:  hooks/check-red-check.test.sh
#
# Needs jq. It exits 2 without jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-red-check.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-red-check.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0 n=0
verdict() {  # $1 = fake bind output, $2 = report text, $3 = stop_hook_active
    local input out
    printf '#!/usr/bin/env bash\nprintf "%%b" %q\n' "$1" >"$TMP/bind.sh"
    chmod +x "$TMP/bind.sh"
    input=$(jq -cn --arg t "$2" --argjson a "$3" '{stop_hook_active:$a,last_assistant_message:$t}')
    out=$(CHECK_RED_CHECK_BIND="$TMP/bind.sh" bash "$HOOK" <<<"$input")
    if [ -z "$out" ]; then echo pass; return 0; fi
    printf '%s' "$out" | jq -r 'if .decision then .decision elif .systemMessage then "notice" else "other" end'
}
row() {  # $1 = name, $2 = expected, $3 = bind output, $4 = text, $5 = stop_hook_active (default false)
    n=$((n + 1))
    local got
    got=$(verdict "$3" "$4" "${5:-false}")
    if [ "$got" = "$2" ]; then pass=$((pass + 1)); else
        fail=$((fail + 1))
        echo "FAIL row $n: $1 (want $2, got $got)"
    fi
}

RED="pr\t12\topen\tfalse\tfalse\tfailure\tabc123\thttps://example.test/pulls/12\n"
RED_DRAFT="pr\t12\topen\ttrue\tfalse\tfailure\tabc123\thttps://example.test/pulls/12\n"
GREEN="pr\t12\topen\tfalse\ttrue\tsuccess\tabc123\thttps://example.test/pulls/12\n"
PENDING="pr\t12\topen\tfalse\tfalse\tpending\tabc123\thttps://example.test/pulls/12\n"
CLOSED="pr\t12\tclosed\tfalse\tfalse\tfailure\tabc123\thttps://example.test/pulls/12\n"

row "a red ready pull request blocks" block "$RED" "Done. A peer said not to wait."
row "a red draft blocks" block "$RED_DRAFT" "Reported to the clearinghouse. Idle."
row "a green pull request passes" pass "$GREEN" "Done."
row "a pending pull request passes" pass "$PENDING" "CI runs."
row "a closed pull request passes" pass "$CLOSED" "Done."
row "no pull request passes" pass "" "Done."
row "a rerun in the report passes" pass "$RED" "The job is red. I rerun it once and watch."
row "a fix in progress passes" pass "$RED" "I am fixing the cause now."
row "a filed flake issue passes" pass "$RED" "A flake. I filed an issue for the flake."
row "a hand-over to the patrol passes" pass "$RED" "I handed it to the patrol. It replied TAKEN."
row "no patrol still blocks" block "$RED" "No patrol runs. Done."
row "the second stop prints one line" notice "$RED" "Done." true

# Block message content.
n=$((n + 1))
printf '#!/usr/bin/env bash\nprintf "%%b" %q\n' "$RED" >"$TMP/bind.sh"
chmod +x "$TMP/bind.sh"
out=$(CHECK_RED_CHECK_BIND="$TMP/bind.sh" bash "$HOOK" <<<"$(jq -cn '{stop_hook_active:false,last_assistant_message:"Done."}')")
reason=$(printf '%s' "$out" | jq -r '.reason // empty')
if [[ "$reason" == *"vcs pr watch 12"* && "$reason" == *"peer session cannot waive"* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL row $n: block message must name the watcher and the waiver rule"
fi

# Plumbing.
n=$((n + 1))
out=$(printf 'not json' | CHECK_RED_CHECK_BIND="$TMP/bind.sh" bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: bad stdin must pass"; fi
n=$((n + 1))
out=$(jq -cn '{agent_id:"a1",stop_hook_active:false,last_assistant_message:"Done."}' | CHECK_RED_CHECK_BIND="$TMP/bind.sh" bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: subagent stop must pass"; fi

echo "check-red-check.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
