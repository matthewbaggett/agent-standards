#!/usr/bin/env bash
# Print the ward bed table as Markdown. The nurse runs it on each quiet heartbeat.
#
# Usage: bin/ward-table.sh beds.tsv [holds.tsv]
#
# beds.tsv has one bed on each line, with five tab-separated fields:
#   bed, issues (comma list), PR index or "-", last worker status, updated (free text)
#
# For each PR it reads the title, and the latest commit status for each context on the head
# commit. For each distinct issue it reads the issue title once, so every row that names an issue
# shows what the issue is. It reads through the Forgejo scripts of tools/forgejo/:
# forgejo-issue-view.sh (an issue or a PR, one read for each index), forgejo-pr-status.sh,
# forgejo-statuses.sh, and forgejo-pr-list.sh. The PR column comes first, then the Issue column.
# The Issue cell holds the linked number and the title. A bed with more than one issue shows
# each one, joined with "; ". A bed with no PR shows "none yet". Issue and PR numbers link to
# their tracker pages. The CI cell is a bar of coloured squares and the counts, such as "17/19".
# Needs jq, and the tools that those scripts need.
#
# After the beds, it adds one row, with bed "-", for each open PR that no bed owns. The row shows
# the issue named by "Refs #n" or "Closes #n" in the PR body, the CI bar, and a state in the
# Status column: ready to merge, on hold, conflicted, draft, CI running, or CI failing. The
# nurse reads the state to pick the button. A ready PR gets Merge. Any other state gets Wait,
# the reason, and one button for the step that unblocks it. Only a ready PR gets Merge.
#
# holds.tsv is optional. It has one held PR on each line, with three tab-separated fields:
#   PR index, reason, recommended resolution (such as "Rework onto the scripts")
# A PR in holds.tsv shows as on hold, with the reason and the resolution in the Status column.
set -euo pipefail

BEDS=${1:?usage: ward-table.sh beds.tsv [holds.tsv]}
HOLDS=${2:-}
[ -r "$BEDS" ] || { echo "ward-table: cannot read $BEDS" >&2; exit 2; }
[ -z "$HOLDS" ] || [ -r "$HOLDS" ] || { echo "ward-table: cannot read $HOLDS" >&2; exit 2; }

FJ="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../tools/forgejo"
# Two reads moved from scripts into the Taskfile. TASK_EXE names the task binary, as in the tests.
TASKFILE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../Taskfile.yml"

CACHE=$(mktemp -d)
trap 'rm -rf "$CACHE"' EXIT

# run <script> [args]: run one Forgejo script and print its stdout. The tool line on stderr stays
# quiet, unless the script fails. A failure prints the stderr and stops the table.
run() {
    local s=$1 out rc=0
    shift
    case "$s" in
        forgejo-pr-status.sh) out=$("${TASK_EXE:-task}" -x -t "$TASKFILE" forge -- pr-status "$@" 2>"$CACHE/err") || rc=$? ;;
        forgejo-pr-list.sh) out=$("${TASK_EXE:-task}" -x -t "$TASKFILE" forge -- pr-list "$@" 2>"$CACHE/err") || rc=$? ;;
        *) out=$("$FJ/$s" "$@" 2>"$CACHE/err") || rc=$? ;;
    esac
    if [ "$rc" -ne 0 ]; then
        cat "$CACHE/err" >&2
        echo "ward-table: $s failed" >&2
        exit 1
    fi
    printf '%s\n' "$out"
}

# BASE is the web address of the repo. It comes from the address of the first issue or PR that
# the table reads, set by issue_view.
BASE=""

# issue_view <n>: read an issue or a PR once, with forgejo-issue-view.sh, into the cache. The
# first line holds the title and the web address. The body follows the first blank line. A failed
# read leaves an empty file, so the title shows as "?". Call it outside a subshell, so that BASE
# gets set.
issue_view() {
    if [ ! -f "$CACHE/$1" ]; then
        "$FJ/forgejo-issue-view.sh" "$1" 2>/dev/null >"$CACHE/$1" || : >"$CACHE/$1"
    fi
    if [ -z "$BASE" ]; then
        local url
        url=$(awk -F'\t' 'NR == 1 { print $7 }' "$CACHE/$1")
        [ -z "$url" ] || BASE=${url%/*/*}
    fi
}

# issue_title <n>: print the title that issue_view read, with a pipe escaped for a table cell.
issue_title() {
    awk -F'\t' 'NR == 1 { print ($2 == "" ? "?" : $2) }' "$CACHE/$1" | sed 's/|/\\|/g'
}

# bar <success> <pending> <failure>: one square for each check, then the counts.
bar() {
    local s=$1 p=$2 f=$3 out="" i
    for ((i = 0; i < s; i++)); do out+="🟩"; done
    for ((i = 0; i < p; i++)); do out+="🟨"; done
    for ((i = 0; i < f; i++)); do out+="🟥"; done
    printf '%s %s/%s' "$out" "$s" "$((s + p + f))"
}

# ci_counts <sha>: print "success pending failure" for the latest status of each context.
ci_counts() {
    run forgejo-statuses.sh "$1" --latest |
        awk -F'\t' '$2 == "success" { s++ } $2 == "pending" { p++ } $2 == "failure" || $2 == "error" { f++ }
                    END { print s + 0, p + 0, f + 0 }'
}

echo "| Bed | PR | Issue | Description | Status | CI | Updated |"
echo "|---|---|---|---|---|---|---|"
while IFS=$'\t' read -r bed issues pr status updated; do
    [ -z "$bed" ] && continue
    issuecell=""
    IFS=, read -ra arr <<<"$issues"
    for n in "${arr[@]}"; do
        case "$n" in '' | -) continue ;; esac
        issue_view "$n"
        issuecell+="${issuecell:+; }[$n]($BASE/issues/$n) $(issue_title "$n")"
    done
    if [ "$pr" = "-" ]; then
        prcell="none yet"
        title=""
        ci="-"
    else
        issue_view "$pr"
        title=$(awk -F'\t' 'NR == 1 { print $2 }' "$CACHE/$pr")
        sha=$(run forgejo-pr-status.sh "$pr" | cut -f6)
        counts=$(ci_counts "$sha")
        read -r s p f <<<"$counts"
        ci=$(bar "$s" "$p" "$f")
        prcell="[$pr]($BASE/pulls/$pr)"
    fi
    echo "| $bed | $prcell | $issuecell | $title | $status | $ci | $updated |"
done <"$BEDS"

# Open PRs that no bed owns. One row for each, so no unmerged PR hides from the table.
owned=" $(cut -f3 "$BEDS" | tr '\n' ' ')"
prs=$(run forgejo-pr-list.sh --state open --limit 50)
while IFS= read -r row; do
    [ -z "$row" ] && continue
    pr=$(cut -f1 <<<"$row")
    title=$(cut -f2 <<<"$row")
    case "$owned" in *" $pr "*) continue ;; esac
    # forgejo-pr-status.sh row: state, draft, mergeable, conflicted_files, ci, head-sha, url.
    st=$(run forgejo-pr-status.sh "$pr")
    draft=$(cut -f2 <<<"$st")
    mergeable=$(cut -f3 <<<"$st")
    sha=$(cut -f6 <<<"$st")
    # The PR body follows the first blank line of the issue view. The first "Refs #n" or
    # "Closes #n" names the issue.
    issue_view "$pr"
    issue=$(sed '1,/^$/d' "$CACHE/$pr" | grep -oiE '(refs|closes|fixes|resolves) #[0-9]+' | sed -n '1s/.*#//p') || issue=""
    [ -n "$issue" ] || issue="-"
    counts=$(ci_counts "$sha")
    read -r s p f <<<"$counts"
    ci=$(bar "$s" "$p" "$f")
    hold=""
    [ -z "$HOLDS" ] || hold=$(awk -F'\t' -v n="$pr" '$1 == n { print $2 " / " $3; exit }' "$HOLDS")
    if [ "$draft" = "true" ] || grep -qiE '^(WIP|Draft):' <<<"$title"; then
        state="draft"
    elif [ -n "$hold" ]; then
        state="on hold: $hold"
    elif [ "$mergeable" != "true" ]; then
        state="conflicted: conflicts with main / Resolve the conflict"
    elif [ "$f" -gt 0 ]; then
        state="CI failing"
    elif [ "$p" -gt 0 ] || [ "$s" -eq 0 ]; then
        state="CI running"
    else
        state="ready to merge"
    fi
    issuecell="-"
    if [ "$issue" != "-" ]; then
        issue_view "$issue"
        issuecell="[$issue]($BASE/issues/$issue) $(issue_title "$issue")"
    fi
    echo "| - | [$pr]($BASE/pulls/$pr) | $issuecell | $title | $state | $ci | - |"
done <<<"$prs"
