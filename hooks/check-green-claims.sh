#!/usr/bin/env bash
# Stop hook. It checks the facts behind a status report, not the words. An agent can end a turn
# with "PR 12 is green" or "PR 12 is mergeable" and no proof. This hook reads the last assistant
# message, finds each such claim, and tests it against the live tracker and the git history.
# See issue 303. Docs: docs/Topics/Green-Claims.md.
#
# Canonical copy: agent-standards/hooks/check-green-claims.sh. A consuming project symlinks it
# into .claude/hooks/ and registers it as a Stop hook next to triage-loop-stop.sh.
#
# The first version holds three checks. Two more are deferred. See the docs page.
#
#   | Claim in the report                               | Check                                   |
#   |---------------------------------------------------|-----------------------------------------|
#   | Main is green (a line with "main" and green)      | The newest run of main tests the live   |
#   |                                                   | tip, and it ended in success. A sha in  |
#   |                                                   | the line must match the tip.            |
#   | An open PR is green (a line with #N and green)    | The CI state of the live PR head is     |
#   |                                                   | success. A sha in the line must match   |
#   |                                                   | the live head.                          |
#   | An open PR is mergeable (a line with #N and       | `git merge-tree --write-tree` of the    |
#   |   mergeable)                                      | live head into current main is clean.   |
#
# Each claim it cannot confirm prints one line that starts with "Unconfirmed:". The hook blocks
# the report once while any line remains. The stop that follows a block has stop_hook_active set,
# and the hook lets that one pass, as triage-loop-stop.sh does.
#
# A line that denies the claim ("not green", "has conflicts") is no claim. A #N that is not an
# open PR is no claim: the tracker read gives no PR, so the hook skips it. The hook fails open on
# every fault: no jq, bad stdin, no message, or a main tip it cannot read. It names a PR that the
# tracker cannot read only when that PR is open.
#
# Environment, for the test table:
#   GREEN_CLAIMS_TOOLS  directory of the Forgejo scripts. Default: tools/forgejo beside this file.
#   GREEN_CLAIMS_REPO   the git checkout to test merges in. Default: the current directory.
#   GREEN_CLAIMS_BASE   the ref that stands for current main. Default: origin/main.
#
# Test table: hooks/check-green-claims.test.sh.
#
# stdin:  {"session_id":"...","transcript_path":"...","stop_hook_active":bool,
#          "last_assistant_message":"..."}
# stdout: {"decision":"block","reason":"..."} to hold the stop once, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
[ -n "$INPUT" ] || exit 0
# A coordinator session sets AGENT_STANDARDS_COORDINATOR=1. Its Stop turns cost a full context each, so
# the hook lets it stop. See issue 552.
[ "${AGENT_STANDARDS_COORDINATOR:-0}" != 1 ] || exit 0

[ "$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "false" ] || exit 0
[ -z "$(printf '%s' "$INPUT" | jq -r '.agent_id // empty' 2>/dev/null)" ] || exit 0

TEXT=$(printf '%s' "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)
if [ -z "$TEXT" ]; then
    TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
    if [ -n "$TRANSCRIPT" ] && [ -r "$TRANSCRIPT" ]; then
        # shellcheck disable=SC2016  # the $ names are jq variables
        TEXT=$(jq -nR '[inputs | fromjson? | select(.type == "assistant" and .isSidechain != true)
            | .message.content | if type == "string" then . else (map(select(.type == "text") | .text) | join("\n")) end
            | select(length > 0)] | last // ""' -r "$TRANSCRIPT" 2>/dev/null)
    fi
fi
[ -n "$TEXT" ] || exit 0

HERE=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
TOOLS=${GREEN_CLAIMS_TOOLS:-$HERE/../tools/forgejo}
REPO=${GREEN_CLAIMS_REPO:-.}
BASE=${GREEN_CLAIMS_BASE:-origin/main}

GREEN='(^|[^[:alnum:]])(green|passing|passes|passed|ci (is )?(ok|success|fine))([^[:alnum:]]|$)'
NOT_GREEN="(not|isn't|isnt|never|n't|no longer|not yet|un)[[:space:]]*(green|passing|pass)|(^|[^[:alnum:]])red([^[:alnum:]]|$)|failing|fails|failed"
MERGEABLE='mergeable|merges? cleanly|clean merge|no conflicts?'
NOT_MERGEABLE="not (yet )?mergeable|unmergeable|isn't mergeable|conflicting|has conflicts|conflicts with|cannot merge|can't merge|conflicted"

LINES=()
flag() { LINES+=("Unconfirmed: $1"); }

# The first sha-like word in a line: 7 to 40 hex characters, with at least one digit.
cited_sha() {
    printf '%s\n' "$1" | grep -Eo '(^|[^[:alnum:]])[0-9a-f]{7,40}([^[:alnum:]]|$)' |
        tr -c '[:alnum:]\n' ' ' | tr -s ' ' '\n' | grep -E '^[0-9a-f]{7,40}$' | grep -E '[0-9]' | head -n 1
}
# Succeeds when sha $1 is a prefix of sha $2, or the reverse.
same_commit() {
    case "$2" in "$1"*) return 0 ;; esac
    case "$1" in "$2"*) return 0 ;; esac
    return 1
}

check_main() {  # $1 = the report line
    local line=$1 cited tip row run_status run_sha
    git -C "$REPO" fetch -q origin main >/dev/null 2>&1 || true
    tip=$(git -C "$REPO" rev-parse "$BASE" 2>/dev/null) || return 0
    row=$("$TOOLS/forgejo-ci-runs.sh" --branch main --limit 1 2>/dev/null | head -n 1) || row=""
    if [ -z "$row" ]; then
        flag "main is called green, but the tracker gives no CI run of main."
        return 0
    fi
    run_status=$(printf '%s' "$row" | awk -F'\t' '{print $3}')
    run_sha=$(printf '%s' "$row" | awk -F'\t' '{print $5}')
    cited=$(cited_sha "$line")
    if [ -n "$cited" ] && ! same_commit "$cited" "$tip"; then
        flag "main is called green at ${cited}, but the live tip of main is ${tip:0:9}."
    fi
    if ! same_commit "$run_sha" "$tip"; then
        flag "main is called green, but the newest run of main tests ${run_sha:0:9}, not the tip ${tip:0:9}."
    elif [ "$run_status" != "success" ]; then
        flag "main is called green, but run $(printf '%s' "$row" | awk -F'\t' '{print $2}') on tip ${tip:0:9} says ${run_status}."
    fi
}

check_pr() {  # $1 = PR number, $2 = the report line, $3 = green|mergeable
    local n=$1 line=$2 kind=$3 row state ci head cited
    row=$("$TOOLS/forgejo-pr-status.sh" "$n" 2>/dev/null | head -n 1) || return 0
    [ -n "$row" ] || return 0
    state=$(printf '%s' "$row" | awk -F'\t' '{print $1}')
    [ "$state" = "open" ] || return 0
    # The columns are: state draft mergeable conflicted-files ci head-sha url.
    ci=$(printf '%s' "$row" | awk -F'\t' '{print $5}')
    head=$(printf '%s' "$row" | awk -F'\t' '{print $6}')
    cited=$(cited_sha "$line")
    if [ "$kind" = green ]; then
        if [ -n "$cited" ] && ! same_commit "$cited" "$head"; then
            flag "#${n} is called green at ${cited}, but the live head is ${head:0:9}."
        elif [ "$ci" != "success" ]; then
            flag "#${n} is called green, but CI on the live head ${head:0:9} says ${ci}. Watch the run with \`watch-pr.sh ${n}\` (tools/forgejo/watch-pr.sh, or bin/watch-pr.sh) under Monitor, until it exits 0. Don't poll by hand, and don't write the claim before it exits 0."
        fi
    else
        git -C "$REPO" fetch -q origin "refs/pull/${n}/head" >/dev/null 2>&1 || true
        if ! git -C "$REPO" cat-file -e "${head}^{commit}" 2>/dev/null; then
            flag "#${n} is called mergeable, but the live head ${head:0:9} is not in this checkout, so the merge is untested."
        elif ! git -C "$REPO" merge-tree --write-tree "$BASE" "$head" >/dev/null 2>&1; then
            flag "#${n} is called mergeable, but head ${head:0:9} does not merge cleanly into ${BASE}."
        fi
    fi
}

main_done=no
while IFS= read -r line; do
    [ -n "$line" ] || continue
    lower=$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]')
    kinds=""
    if printf '%s' "$lower" | grep -Eq "$GREEN" && ! printf '%s' "$lower" | grep -Eq "$NOT_GREEN"; then
        kinds="green"
    fi
    if printf '%s' "$lower" | grep -Eq "$MERGEABLE" && ! printf '%s' "$lower" | grep -Eq "$NOT_MERGEABLE"; then
        kinds="$kinds mergeable"
    fi
    [ -n "$kinds" ] || continue
    prs=$(printf '%s' "$lower" | grep -Eo '(#|pr |pull request )[0-9]+' | grep -Eo '[0-9]+' | sort -un)
    if [ -n "$prs" ]; then
        for n in $prs; do
            for k in $kinds; do check_pr "$n" "$line" "$k"; done
        done
    elif [ "$main_done" = no ] && [[ " $kinds " == *" green "* ]] &&
        printf '%s' "$lower" | grep -Eq '(^|[^[:alnum:]])main([^[:alnum:]]|$)'; then
        main_done=yes
        check_main "$line"
    fi
done <<<"$TEXT"

[ "${#LINES[@]}" -gt 0 ] || exit 0

REASON="The report holds claims that the live state does not confirm. Check each one, fix the claim or the state, and say what you found. $(printf '%s ' "${LINES[@]}")"
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
