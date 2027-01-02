#!/usr/bin/env bash
# Read one pull request from Forgejo and run check-pr-screenshots.sh on it. It reads the live
# pull request, not the event payload, so a re-run sees an edit or a new attachment.
#
#   scripts/pr-ui-gate.sh <base-ref> <head-ref>
#
# Input (environment): API_URL (https://<forge>/api/v1), REPO (owner/name), PR_NUMBER, and
# TOKEN. check-pr-screenshots.sh reads the rest. Needs curl and jq.
#
# Exit codes: those of check-pr-screenshots.sh. 1 when the pull request cannot be read.
set -euo pipefail

: "${API_URL:?API_URL is not set}" "${REPO:?REPO is not set}" "${PR_NUMBER:?PR_NUMBER is not set}"
here=$(cd -P -- "$(dirname -- "$0")" && pwd)

get() {
    curl -fsS --retry 3 ${TOKEN:+-H "Authorization: token $TOKEN"} "$API_URL/repos/$REPO/$1"
}

pr=$(get "pulls/$PR_NUMBER") || { echo "screenshots: cannot read pull request $PR_NUMBER" >&2; exit 1; }
PR_BODY=$(jq -r '.body // ""' <<<"$pr")
PR_LABELS=$(jq -r '.labels[]?.name' <<<"$pr")

# Pictures and swatch pages on the description and on the comments (vcs attach comments).
# A list that cannot be read counts as empty: the check then fails and names the other ways.
count='[.[] | .name | select(test("\\.(png|jpe?g|gif|webp|svg|mp4|webm)$|swatch.*\\.html$"; "i"))] | length'
on_pr=$(get "issues/$PR_NUMBER/assets" | jq "$count") || on_pr=0
on_comments=$(get "issues/$PR_NUMBER/comments" | jq "[.[].assets // [] | .[]] | $count") || on_comments=0
PR_ASSET_COUNT=$((${on_pr:-0} + ${on_comments:-0}))

export PR_BODY PR_LABELS PR_ASSET_COUNT
exec "$here/check-pr-screenshots.sh" "$@"
