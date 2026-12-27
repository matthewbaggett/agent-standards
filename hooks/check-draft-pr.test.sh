#!/usr/bin/env bash
# Table test for check-draft-pr.sh. Each row builds a fake `vcs` binary, feeds the hook a
# Stop event, and checks the verdict: "block" when the hook holds the stop, "pass" when it says
# nothing, "notice" when it lets the stop pass and prints one line.
# Run it from anywhere:  hooks/check-draft-pr.test.sh
#
# Needs jq. It exits 2 without jq.
set -uo pipefail

command -v jq >/dev/null 2>&1 || { echo "check-draft-pr.test: jq is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/check-draft-pr.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0 n=0
verdict() {  # $1 = fake bind output, $2 = report text, $3 = stop_hook_active
    local input out
    printf '#!/usr/bin/env bash\nprintf "%%b" %q\n' "$1" >"$TMP/bind.sh"
    chmod +x "$TMP/bind.sh"
    input=$(jq -cn --arg t "$2" --argjson a "$3" '{stop_hook_active:$a,last_assistant_message:$t}')
    out=$(CHECK_DRAFT_PR_BIND="$TMP/bind.sh" bash "$HOOK" <<<"$input")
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

DRAFT_GREEN="pr\t12\topen\ttrue\tfalse\tsuccess\tabc123\thttps://example.test/pulls/12\n"
READY_GREEN="pr\t12\topen\tfalse\ttrue\tsuccess\tabc123\thttps://example.test/pulls/12\n"
DRAFT_PENDING="pr\t12\topen\ttrue\tfalse\tpending\tabc123\thttps://example.test/pulls/12\n"
DRAFT_RED="pr\t12\topen\ttrue\tfalse\tfailure\tabc123\thttps://example.test/pulls/12\n"
DRAFT_CLOSED="pr\t12\tclosed\ttrue\tfalse\tsuccess\tabc123\thttps://example.test/pulls/12\n"

row "a green draft blocks" block "$DRAFT_GREEN" "Done. The change is pushed."
row "a draft handed to the patrol passes" pass "$DRAFT_GREEN" "Handed the pull request to the patrol. It replied TAKEN."
row "a ready pull request passes" pass "$READY_GREEN" "Done. The change is pushed."
row "a pending draft passes" pass "$DRAFT_PENDING" "Done. CI runs."
row "a red draft passes" pass "$DRAFT_RED" "CI is red. I fix it next."
row "a closed draft passes" pass "$DRAFT_CLOSED" "Done."
row "no pull request passes" pass "" "Done."
row "named open work passes" pass "$DRAFT_GREEN" "The pull request stays a draft. Work remains on the parser."
row "still a draft passes" pass "$DRAFT_GREEN" "It is still a draft until the test lands."
row "the second stop prints one line" notice "$DRAFT_GREEN" "Done." true

# Block message content.
n=$((n + 1))
printf '#!/usr/bin/env bash\nprintf "%%b" %q\n' "$DRAFT_GREEN" >"$TMP/bind.sh"
chmod +x "$TMP/bind.sh"
out=$(CHECK_DRAFT_PR_BIND="$TMP/bind.sh" bash "$HOOK" <<<"$(jq -cn '{stop_hook_active:false,last_assistant_message:"Done."}')")
reason=$(printf '%s' "$out" | jq -r '.reason // empty')
if [[ "$reason" == *"vcs pr ready 12"* && "$reason" == *"draft or ready"* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL row $n: block message must name the ready command and the wrap-up"
fi

# Plumbing.
n=$((n + 1))
out=$(printf 'not json' | CHECK_DRAFT_PR_BIND="$TMP/bind.sh" bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: bad stdin must pass"; fi
n=$((n + 1))
out=$(jq -cn '{agent_id:"a1",stop_hook_active:false,last_assistant_message:"Done."}' | CHECK_DRAFT_PR_BIND="$TMP/bind.sh" bash "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL row $n: subagent stop must pass"; fi

echo "check-draft-pr.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
