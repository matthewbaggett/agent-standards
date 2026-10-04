#!/usr/bin/env bash
# Print the ward bed table as Markdown. The nurse runs it on each quiet heartbeat.
#
# Usage: bin/ward-table.sh beds.tsv
#
# beds.tsv has one bed on each line, with five tab-separated fields:
#   bed, issues (comma list), PR index or "-", last worker status, updated (free text)
#
# For each PR it reads the title and the latest commit status for each context on the head
# commit, through `tea api`. Issue and PR numbers link to their tracker pages. The CI cell is a
# bar of coloured squares and the counts, such as "17/19". Needs tea and jq.
set -euo pipefail

BEDS=${1:?usage: ward-table.sh beds.tsv}
[ -r "$BEDS" ] || { echo "ward-table: cannot read $BEDS" >&2; exit 2; }

BASE=$(tea api '/repos/{owner}/{repo}' | jq -r .html_url)

# bar <success> <pending> <failure>: one square for each check, then the counts.
bar() {
    local s=$1 p=$2 f=$3 out="" i
    for ((i = 0; i < s; i++)); do out+="🟩"; done
    for ((i = 0; i < p; i++)); do out+="🟨"; done
    for ((i = 0; i < f; i++)); do out+="🟥"; done
    printf '%s %s/%s' "$out" "$s" "$((s + p + f))"
}

echo "| Bed | Issue | PR | Description | Status | CI | Updated |"
echo "|---|---|---|---|---|---|---|"
while IFS=$'\t' read -r bed issues pr status updated; do
    [ -z "$bed" ] && continue
    links=""
    IFS=, read -ra arr <<<"$issues"
    for n in "${arr[@]}"; do links+="[$n]($BASE/issues/$n) "; done
    if [ "$pr" = "-" ]; then
        prcell="none"
        title=""
        ci="-"
    else
        json=$(tea api "/repos/{owner}/{repo}/pulls/$pr")
        title=$(jq -r .title <<<"$json")
        sha=$(jq -r .head.sha <<<"$json")
        counts=$(tea api "/repos/{owner}/{repo}/commits/$sha/statuses" |
            jq -r 'group_by(.context) | map(sort_by(.id) | last | .status)
                   | [(map(select(.=="success"))|length), (map(select(.=="pending"))|length),
                      (map(select(.=="failure" or .=="error"))|length)] | @tsv')
        read -r s p f <<<"$counts"
        ci=$(bar "$s" "$p" "$f")
        prcell="[$pr]($BASE/pulls/$pr)"
    fi
    echo "| $bed | $links| $prcell | $title | $status | $ci | $updated |"
done <"$BEDS"
