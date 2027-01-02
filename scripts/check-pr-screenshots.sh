#!/usr/bin/env bash
# UI screenshot gate: a pull request that changes what a user sees carries screenshots or
# swatches. A draft is no exception. The guide is docs/Topics/UI-Screenshot-Gate.md.
#
#   scripts/check-pr-screenshots.sh <base-ref> <head-ref>
#
# Which files are UI, first match wins:
#   1. The declaration file .ui-paths, read from both refs. One extended regular expression
#      per line, `!` in front excludes, `#` starts a comment line. A file counts when the
#      rules of either ref match it, so a pull request cannot hide its own change.
#   2. VISUAL_PATHS_RE.
#   3. The Symfony default (templates/, assets/, public styles and scripts).
#
# Input (environment, so a workflow passes the pull request and the script stays testable):
#   UI_PATHS_FILE      the declaration file. Default .ui-paths.
#   UI_PATHS_REQUIRED  1 fails a repository with no declaration and no VISUAL_PATHS_RE.
#   PR_BODY            the pull request description.
#   PR_ASSET_COUNT     how many image, video or swatch files are attached. Default 0.
#
# Proof, in the visible part of the description (comments and code blocks do not count):
#   1. An image or video link `.../raw/commit/<sha>/<path>`, or a swatch page link
#      `.../src/commit/<sha>/...swatch....html`. A branch link does not count.
#   2. An embedded Forgejo attachment.
#   3. Or an attached file (PR_ASSET_COUNT).
# A change that a user cannot see is marked with a line of its own:
#   No visual change: <why, in three words or more>
#
# Exit 0 = exempt, marked or proven. 1 = a visual change with no proof, or a fault that
# stops the check. 64 = usage error.
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: check-pr-screenshots.sh <base-ref> <head-ref>" >&2
    exit 64
fi
base=$1
head=$2
paths_file=${UI_PATHS_FILE:-.ui-paths}
default_re='^(app/)?(templates|assets)/|^(app/)?public/.*\.(css|js|scss)$'

die() { echo "screenshots: $*" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Three-dot: only what this branch adds since it left the base. --no-renames, so a file that
# moves out of a UI path still shows. A git failure must fail the check, never empty the list.
git -c core.quotePath=false diff --no-renames --name-only "$base...$head" >"$tmp/changed" ||
    die "git could not compare $base and $head. Check out with the full history."

# match <rules file>: print each changed file that the rules name.
match() {
    local inc="$tmp/inc" exc="$tmp/exc" rc=0
    sed -e 's/\r$//' -e 's/[[:space:]]*$//' -e '/^#/d' -e '/^$/d' "$1" >"$tmp/rules"
    grep -v '^!' "$tmp/rules" >"$inc" || true
    sed -n 's/^!//p' "$tmp/rules" >"$exc"
    [ -s "$inc" ] || return 0
    grep -E -f "$inc" "$tmp/changed" >"$tmp/hit" || rc=$?
    [ "$rc" -le 1 ] || die "a rule in $paths_file is not a valid regular expression."
    if [ -s "$exc" ]; then
        rc=0
        grep -vE -f "$exc" "$tmp/hit" || rc=$?
        [ "$rc" -le 1 ] || die "a rule in $paths_file is not a valid regular expression."
    else
        cat "$tmp/hit"
    fi
}

declared=0
: >"$tmp/visual"
for ref in "$base" "$head"; do
    if git show "$ref:$paths_file" >"$tmp/decl" 2>/dev/null; then
        declared=1
        match "$tmp/decl" >>"$tmp/visual"
    fi
done
if [ "$declared" = 0 ]; then
    if [ -z "${VISUAL_PATHS_RE:-}" ] && [ "${UI_PATHS_REQUIRED:-0}" = 1 ]; then
        die "no $paths_file in this repository. Add one that names the UI files."
    fi
    printf '%s\n' "${VISUAL_PATHS_RE:-$default_re}" >"$tmp/decl"
    match "$tmp/decl" >"$tmp/visual"
fi
sort -u -o "$tmp/visual" "$tmp/visual"

if [ ! -s "$tmp/visual" ]; then
    echo "screenshots: no UI file changed - exempt"
    exit 0
fi

# The description as a reader sees it: no HTML comments, no code blocks, no code spans. An
# open comment or block hides the rest, which is also what the reader sees.
# shellcheck disable=SC2016 # The backticks are literal: they strip Markdown code spans.
printf '%s\n' "${PR_BODY:-}" | tr -d '\r' | awk '
    /^[ \t]*(```|~~~)/ && !comment { fence = !fence; next }
    fence { next }
    {
        line = $0; out = ""
        while (line != "") {
            if (comment) {
                i = index(line, "-->")
                if (!i) break
                line = substr(line, i + 3); comment = 0
            } else {
                i = index(line, "<!--")
                if (!i) { out = out line; break }
                out = out substr(line, 1, i - 1); line = substr(line, i + 4); comment = 1
            }
        }
        print out
    }' | sed 's/`[^`]*`//g' >"$tmp/body"

has() { grep -Eiq -e "$1" "$tmp/body"; }

media='(png|jpe?g|gif|webp|svg|mp4|webm)'
pinned='/commit/[0-9a-f]{7,40}/[^) "'"'"'>]*'
uuid='/attachments/[0-9a-f-]{36}'

if has "/(raw|media)$pinned\.$media([^a-z0-9]|\$)"; then
    echo "screenshots: commit-pinned picture found in the description"
    exit 0
fi
if has "/(raw|src|media)${pinned}swatch[^) \"'>]*\.html"; then
    echo "screenshots: commit-pinned swatch page found in the description"
    exit 0
fi
if has "!\[[^]]*\]\([^)]*$uuid" || has "<(img|video|source)[^>]*$uuid"; then
    echo "screenshots: attached picture found in the description"
    exit 0
fi
if [ "${PR_ASSET_COUNT:-0}" -gt 0 ] 2>/dev/null; then
    echo "screenshots: ${PR_ASSET_COUNT} attached picture(s) or swatch(es) found"
    exit 0
fi

# The mark for a change that a user cannot see. The reason is in the description, so the
# reviewer reads it. A placeholder or a word or two is not a reason.
reason=$(sed -nE 's/^[[:space:]]*(\*\*)?[Nn]o [Vv]isual [Cc]hange:(\*\*)?[[:space:]]*(.*)$/\3/p' "$tmp/body" |
    awk 'NF >= 3 && !/^</ { print; exit }')
if [ -n "$reason" ]; then
    echo "screenshots: marked as no visual change. Reviewer, check this reason:"
    echo "  $reason"
    exit 0
fi

{
    echo "screenshots: this pull request changes the UI but shows no screenshot and no swatch."
    echo "A draft needs them too."
    echo
    echo "UI files changed:"
    sed 's/^/  /' "$tmp/visual"
    echo
    echo "Do one of these, then edit the description (the edit runs this check again):"
    echo "  1. Commit the picture and embed it with a commit-pinned link:"
    echo "       ![what it shows](https://<forge>/<owner>/<repo>/raw/commit/<sha>/<path>.png)"
    echo "  2. Attach it: vcs attach <number> <file>"
    echo "  3. If a user can see no difference, add this line to the description:"
    echo "       No visual change: <why, in three words or more>"
    if grep -qxF no-visual-change <<<"${PR_LABELS:-}"; then
        echo
        echo "The label 'no-visual-change' does not pass on its own. State the reason as above."
    fi
} >&2
exit 1
