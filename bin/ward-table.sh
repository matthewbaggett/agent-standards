#!/usr/bin/env bash
# Print the ward bed table as Markdown. The nurse runs it on each quiet heartbeat.
#
# Usage: bin/ward-table.sh beds.tsv [holds.tsv]
#
# beds.tsv has one bed on each line, with five tab-separated fields:
#   bed, issues (comma list), PR index or "-", last worker status, updated (free text)
#
# For each PR it reads the title and the latest commit status for each context on the head
# commit, through `tea api`. For each distinct issue it reads the issue title once, so every row
# that names an issue shows what the issue is. The Issue title column holds the title. A bed with
# more than one issue shows "#n title" for each, joined with "; ". Issue and PR numbers link to
# their tracker pages. The CI cell is a bar of coloured squares and the counts, such as "17/19".
# Needs tea and jq.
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

BASE=$(tea api '/repos/{owner}/{repo}' | jq -r .html_url)

CACHE=$(mktemp -d)
trap 'rm -rf "$CACHE"' EXIT

# issue_title <n>: print the issue title, with a pipe escaped for a table cell. One tracker read
# for each distinct issue: the result lands in the cache directory. A failed read prints "?".
issue_title() {
    if [ ! -f "$CACHE/$1" ]; then
        { tea api "/repos/{owner}/{repo}/issues/$1" 2>/dev/null | jq -r '.title // "?"' 2>/dev/null || echo "?"; } >"$CACHE/$1"
    fi
    sed 's/|/\\|/g' "$CACHE/$1"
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
    tea api "/repos/{owner}/{repo}/commits/$1/statuses" |
        jq -r 'group_by(.context) | map(sort_by(.id) | last | .status)
               | [(map(select(.=="success"))|length), (map(select(.=="pending"))|length),
                  (map(select(.=="failure" or .=="error"))|length)] | @tsv'
}

echo "| Bed | Issue | Issue title | PR | Description | Status | CI | Updated |"
echo "|---|---|---|---|---|---|---|---|"
while IFS=$'\t' read -r bed issues pr status updated; do
    [ -z "$bed" ] && continue
    links=""
    titles=""
    IFS=, read -ra arr <<<"$issues"
    for n in "${arr[@]}"; do
        case "$n" in '' | -) continue ;; esac
        links+="[$n]($BASE/issues/$n) "
        if [ "${#arr[@]}" -gt 1 ]; then
            titles+="${titles:+; }#$n $(issue_title "$n")"
        else
            titles=$(issue_title "$n")
        fi
    done
    if [ "$pr" = "-" ]; then
        prcell="none"
        title=""
        ci="-"
    else
        json=$(tea api "/repos/{owner}/{repo}/pulls/$pr")
        title=$(jq -r .title <<<"$json")
        sha=$(jq -r .head.sha <<<"$json")
        read -r s p f <<<"$(ci_counts "$sha")"
        ci=$(bar "$s" "$p" "$f")
        prcell="[$pr]($BASE/pulls/$pr)"
    fi
    echo "| $bed | $links| $titles | $prcell | $title | $status | $ci | $updated |"
done <"$BEDS"

# Open PRs that no bed owns. One row for each, so no unmerged PR hides from the table.
owned=" $(cut -f3 "$BEDS" | tr '\n' ' ')"
prs=$(tea api '/repos/{owner}/{repo}/pulls?state=open&limit=50')
while IFS=$'\t' read -r pr title sha mergeable draft issue; do
    [ -z "$pr" ] && continue
    case "$owned" in *" $pr "*) continue ;; esac
    read -r s p f <<<"$(ci_counts "$sha")"
    ci=$(bar "$s" "$p" "$f")
    hold=""
    [ -z "$HOLDS" ] || hold=$(awk -F'\t' -v n="$pr" '$1 == n { print $2 " / " $3; exit }' "$HOLDS")
    if [ "$draft" = "true" ]; then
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
    issuetitle="-"
    if [ "$issue" != "-" ]; then
        issuecell="[$issue]($BASE/issues/$issue)"
        issuetitle=$(issue_title "$issue")
    fi
    echo "| - | $issuecell | $issuetitle | [$pr]($BASE/pulls/$pr) | $title | $state | $ci | - |"
done < <(jq -r '.[] | [.number, .title, .head.sha, (.mergeable | tostring),
        (((.draft == true) or (.title | test("^(WIP|Draft):"; "i"))) | tostring),
        ((.body // "") | capture("(?i)(refs|closes|fixes|resolves) #(?<n>[0-9]+)").n // "-")] | @tsv' <<<"$prs")
