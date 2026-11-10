#!/usr/bin/env bash
# Visual-change evidence check: a pull request that changes what a user sees carries screenshots.
#
# The rule is in .claude/agent-standards/CLAUDE.md § "Show, don't just tell" and
# docs/Topics/VCS.md § Pull requests. A visual change is a change to a template, a stylesheet,
# or Stimulus/Turbo front-end code. Back-end, API, test and doc-only changes are exempt.
#
# Project-neutral, so it can move into agent-standards. The default paths cover a Symfony app
# with Twig, AssetMapper or Encore and Turbo, flat (templates/, assets/) or under app/.
# Another layout sets VISUAL_PATHS_RE (an extended regular expression).
#
#   scripts/check-pr-screenshots.sh <base-ref> <head-ref>
#
# Input (environment, so a workflow passes the event payload and the script stays testable):
#   VISUAL_PATHS_RE the paths that count as visual. Optional.
#   PR_BODY         the pull request description.
#   PR_LABELS       the label names, one per line. The label `no-visual-change` skips the check.
#   PR_ASSET_COUNT  how many Forgejo attachments the pull request has. Optional, default 0.
#
# Evidence that counts (durable, never a chat paste):
#   1. An image link `.../raw/commit/<sha>/<path>.(png|jpg|jpeg|gif|webp|svg|mp4|webm)`.
#      A `raw/branch/` link does not count: it breaks when the branch is deleted.
#   2. A Forgejo attachment: an `/attachments/<uuid>` link in the body, or PR_ASSET_COUNT > 0.
#
# Exit 0 = exempt, labelled, or evidenced. Exit 1 = a visual change with no evidence.
set -euo pipefail

VISUAL_RE=${VISUAL_PATHS_RE:-'^(app/)?(templates|assets)/|^(app/)?public/.*\.(css|js|scss)$'}
SKIP_LABEL='no-visual-change'

base=${1:?usage: check-pr-screenshots.sh <base-ref> <head-ref>}
head=${2:?usage: check-pr-screenshots.sh <base-ref> <head-ref>}

# Three-dot: only what this branch adds since it left the base.
visual=$(git diff --name-only "$base...$head" | grep -E "$VISUAL_RE" || true)

if [ -z "$visual" ]; then
    echo "screenshots: no template or front-end change - exempt"
    exit 0
fi

if printf '%s\n' "${PR_LABELS:-}" | grep -qxF "$SKIP_LABEL"; then
    echo "screenshots: label '$SKIP_LABEL' set - skipped. Reviewer: confirm the change is not visible."
    exit 0
fi

body=${PR_BODY:-}
media='(png|jpe?g|gif|webp|svg|mp4|webm)'

if printf '%s' "$body" | grep -Eiq "/raw/commit/[0-9a-f]{7,40}/[^) \"'>]+\.$media"; then
    echo "screenshots: commit-pinned evidence found in the pull request body"
    exit 0
fi
if printf '%s' "$body" | grep -Eq '/attachments/[0-9a-f-]{36}'; then
    echo "screenshots: attachment found in the pull request body"
    exit 0
fi
if [ "${PR_ASSET_COUNT:-0}" -gt 0 ] 2>/dev/null; then
    echo "screenshots: ${PR_ASSET_COUNT} pull request attachment(s) found"
    exit 0
fi

{
    echo "screenshots: this pull request changes the UI but carries no screenshots."
    echo
    echo "Visual files changed:"
    printf '%s\n' "$visual" | sed 's/^/  /'
    echo
    echo "Add durable evidence (see VCS.md, Pull requests):"
    echo "  1. Commit the image (docs/ ...) and embed it in the PR body with a commit-pinned link:"
    echo "       ![before/after](https://git.grey.ooo/<owner>/<repo>/raw/commit/<sha>/<path>.png)"
    echo "  2. Or attach it to the pull request (Forgejo asset upload)."
    echo "Not a visual change after all? Add the label '$SKIP_LABEL' and say why in the body."
} >&2
exit 1
