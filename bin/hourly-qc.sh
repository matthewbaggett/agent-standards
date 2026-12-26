#!/usr/bin/env bash
# The shared part of the hourly checklist. It reads state and runs no test suite.
#
# It checks five things:
#   1. The newest CI run on main did not fail.
#   2. No open pull request has a red CI or a merge conflict.
#   3. At least one CI runner is active or idle.
#   4. No checklist lock stays in the state file after its time ran out. That is a crashed run.
#   5. agent-standards only: each consumer in docs/consumers/registry.tsv has the restamp
#      workflow and the wiring check in CI. consumers-sweep.sh --ci-gaps reads the API. A project
#      with no registry skips this check. A consumer that the token can't read shows in one line.
#      The job token of a CI run reads this repository only, so set CONSUMER_READ_TOKEN.
#
# Usage:  bin/hourly-qc.sh [--repo owner/name]
# stdout: "hourly-qc: ok" when every check passes. Otherwise one line for each finding, each
#         starting with "hourly-qc: ".
# Exit:   0 when no check found a problem, or when each finding is a red CI or a merge conflict
#         on an open pull request, or an unreadable consumer. 1 on any other finding, and on a
#         call that failed. 2 on a usage error. A red pull request is normal work, so it does not
#         fail the cron run.
# env:    VCS_BIN          the vcs binary. Default: vcs on PATH.
#         HOURLY_QC_SWEEP  the sweep script for check 5. Default: tools/consumers/consumers-sweep.sh
#                          of this checkout. A missing file skips the check.
#         CONSUMER_READ_TOKEN  the token check 5 reads the consumers with. Default: VCS_TOKEN.
#         FORGEJO_TOOL     passed through to the binary. A cron runner sets it to curl.
#
# The script files no issue and writes no state. The caller does that, from the printed lines
# and not from the exit code alone. The hourly cron workflow fails its run on exit 1, and the
# failure notice opens the issue. See docs/Topics/Checklists.md.
set -uo pipefail

SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)

repo_args=()
while [ $# -gt 0 ]; do
    case $1 in
        --repo) [ $# -ge 2 ] || { echo "hourly-qc: --repo takes owner/name" >&2; exit 2; }; repo_args=(--repo "$2"); shift 2 ;;
        *) echo "Usage: bin/hourly-qc.sh [--repo owner/name]" >&2; exit 2 ;;
    esac
done

VCS=${VCS_BIN:-vcs}

findings=()
failed=0
report() { findings+=("$1"); }              # shows the finding
note() { report "$1"; failed=1; }           # shows the finding and fails the run

# A failed call keeps its last line of stderr, so a finding says why. The sweep prints an info
# line first, and the error comes last. Without it the cause hides
# in the runner log, or is lost.
errfile=$(mktemp)
trap 'rm -f "$errfile"' EXIT
why() {
    local line
    line=$(tail -n 1 "$errfile" 2>/dev/null | cut -c 1-200)
    if [ -n "$line" ]; then printf ': %s' "$line"; fi
}

to_epoch() {
    date -u -d "$1" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null
}

# 1. The newest run on main.
if rows=$("$VCS" ci runs --branch main --limit 1 ${repo_args[@]+"${repo_args[@]}"} 2>"$errfile"); then
    status=$(printf '%s\n' "$rows" | awk -F'\t' 'NR == 1 { print $3 }')
    url=$(printf '%s\n' "$rows" | awk -F'\t' 'NR == 1 { print $7 }')
    [ "$status" != failure ] || note "CI on main is red: $url"
else
    note "could not read the CI runs of main$(why)"
fi

# 2. Open pull requests with a red CI or a conflict.
if rows=$("$VCS" pr list --ci ${repo_args[@]+"${repo_args[@]}"} 2>"$errfile"); then
    while IFS=$'\t' read -r idx _ _ _ mergeable ci _; do
        [ -n "$idx" ] || continue
        [ "$ci" != failure ] || report "pull request $idx has a red CI"
        [ "$mergeable" != false ] || report "pull request $idx has a merge conflict"
    done <<<"$rows"
else
    note "could not list the open pull requests$(why)"
fi

# 3. The runners. A token without the admin scope gets exit 77. That is a skipped check.
rows=$("$VCS" runners list 2>"$errfile"); rc=$?
if [ "$rc" -eq 0 ]; then
    live=$(printf '%s\n' "$rows" | awk -F'\t' '$3 == "active" || $3 == "idle" { n++ } END { print n + 0 }')
    [ "$live" -gt 0 ] || note "no CI runner is active or idle"
elif [ "$rc" -ne 77 ]; then
    note "could not list the CI runners$(why)"
fi

# 4. A lock that ran out and stayed. The helper sits beside this script, or in a project's hooks.
state_sh="$HERE/project-state.sh"
[ -x "$state_sh" ] || state_sh="$HERE/../bin/project-state.sh"
if [ -x "$state_sh" ]; then
    now=$(date -u +%s)
    while IFS=$'\t' read -r key val; do
        case $key in checklist.*.lock_until) ;; *) continue ;; esac
        t=$(to_epoch "$val" || true)
        [ -z "$t" ] || [ "$t" -gt "$now" ] || note "the lock $key ran out at $val and stays. A checklist run crashed"
    done < <("$state_sh" list 2>/dev/null)
fi

# 5. Consumers without the restamp job. Only the agent-standards checkout has the registry.
sweep=${HOURLY_QC_SWEEP:-$HERE/../tools/consumers/consumers-sweep.sh}
registry=$HERE/../docs/consumers/registry.tsv
if [ -x "$sweep" ] && [ -f "$registry" ]; then
    rc=0
    rows=$(VCS_TOKEN=${CONSUMER_READ_TOKEN:-${VCS_TOKEN:-}} "$sweep" --registry "$registry" --ci-gaps 2>"$errfile") || rc=$?
    gaps=$(printf '%s\n' "$rows" | tail -n +2)
    if [ -n "$gaps" ]; then
        unread=()
        while IFS=$'\t' read -r repo _ _ _ _ _ restamp ci verdict _; do
            [ -n "$repo" ] || continue
            if [ "$verdict" = unreadable ]; then unread+=("$repo"); continue; fi
            note "consumer $repo lacks the restamp job (restamp=$restamp, ci=$ci). Plan: tools/consumers/consumers-restamp-pr.sh --repo $repo"
        done <<<"$gaps"
        if [ "${#unread[@]}" -gt 0 ]; then
            list=$(printf '%s, ' "${unread[@]}")
            report "could not read ${#unread[@]} consumers, so their restamp job is unchecked: ${list%, }"
        fi
    elif [ "$rc" -ne 0 ]; then
        note "could not sweep the consumers for the restamp job$(why)"
    fi
fi

if [ "${#findings[@]}" -eq 0 ]; then
    echo "hourly-qc: ok"
    exit 0
fi
printf 'hourly-qc: %s\n' "${findings[@]}"
exit "$failed"
