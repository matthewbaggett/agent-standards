#!/usr/bin/env bash
# Print the id of the one triage-loop session that runs in the caller's project. Print nothing
# when none matches.
#
# Usage: bin/find-triage-loop.sh [project-root] < sessions.json
#        bin/find-triage-loop.sh [project-root] < sessions.tsv
#
# project-root defaults to `git rev-parse --show-toplevel` of the current directory.
# A path under <root>/.claude/worktrees/<name> reduces to <root>.
#
# stdin takes one of two formats. This script can't call the session tools.
#   1. The JSON from `mcp__ccd_session_mgmt__list_sessions`, with no change. It is an array,
#      or an object with a `sessions` array. The script reads `sessionId`, `cwd`, `title`,
#      `branch`, `lastActivityAt` and `isArchived` with `jq`. It detects this format from the
#      first non-blank character, `[` or `{`.
#   2. One candidate session on each line, with five or six tab-separated fields:
#      id, cwd, title, branch, lastActivityAt, isArchived
#      The sixth field is optional. A line with five fields counts as not archived.
#
# Exit codes:
#   0  a match, or a valid empty result (blank input, an empty JSON array, no match)
#   2  no project root, or JSON input with no `jq`
#   3  bad input: JSON that is not a session list, or no line with five tab-separated
#      fields. A warning goes to stderr.
#
# A candidate matches when ALL hold:
#   1. its title or branch matches /triage.?loop/i outside the words "failure-triage loop",
#      which name the session of /failure-triage, and
#   2. its project root (its cwd, reduced) equals the caller's project root, and
#   3. its isArchived field is not "true". `send_message` refuses an archived session.
# The repository slug of `git remote get-url origin` is a second check. It must agree. It is
# never the match, because one repository has many checkouts and many worktrees.
#
# With two or more matches the script picks the latest lastActivityAt and prints
# "chose 1 of N" on stderr. It never prints two ids.
set -uo pipefail

# reduce <path>: strip a trailing slash, and a /.claude/worktrees/<name>... suffix.
reduce() {
    local p=$1
    while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
    case "$p" in
        */.claude/worktrees/*) p=${p%%/.claude/worktrees/*} ;;
        */.claude/worktrees) p=${p%/.claude/worktrees} ;;
    esac
    if [ -d "$p" ]; then p=$(cd "$p" && pwd -P); fi
    printf '%s' "$p"
}

# slug <root>: owner/repo from the origin remote, lowercase. Empty when unreadable.
slug() {
    local url
    url=$(git -C "$1" remote get-url origin 2>/dev/null) || return 0
    url=${url%.git}
    url=${url%/}
    url=${url#*://}
    url=${url#*@}
    url=${url#*[:/]}
    printf '%s' "$url" | tr '[:upper:]' '[:lower:]'
}

if [ $# -ge 1 ] && [ -n "$1" ]; then
    CALLER_RAW=$1
else
    CALLER_RAW=$(git rev-parse --show-toplevel 2>/dev/null) || {
        echo "find-triage-loop: not in a git checkout and no project root given" >&2
        exit 2
    }
fi
CALLER=$(reduce "$CALLER_RAW")
CALLER_SLUG=$(slug "$CALLER")

INPUT=$(cat)
# A blank input is an empty listing. Exit 0 with no output.
case "$INPUT" in *[![:space:]]*) ;; *) exit 0 ;; esac

# The first non-blank character `[` or `{` marks the JSON that `list_sessions` returns.
# Convert it to the tab-separated lines. A `{` input needs a `sessions` array inside it.
FIRST=$(printf '%s' "$INPUT" | tr -d '[:space:]' | cut -c1)
if [ "$FIRST" = "[" ] || [ "$FIRST" = "{" ]; then
    command -v jq >/dev/null 2>&1 || {
        echo "find-triage-loop: jq is required to read JSON input" >&2
        exit 2
    }
    INPUT=$(printf '%s' "$INPUT" | jq -r '
        (if type == "array" then . else .sessions end)[]
        | [.sessionId, .cwd, .title, .branch, .lastActivityAt, .isArchived]
        | map((. // "") | tostring | gsub("[\t\r\n]"; " ") | if . == "" then "-" else . end)
        | join("\t")' 2>/dev/null) || {
        echo "find-triage-loop: the JSON input is not a list_sessions array" >&2
        exit 3
    }
    # A valid but empty array is an empty listing.
    [ -n "$INPUT" ] || exit 0
fi

MATCHES=()   # each entry is "<lastActivityAt><TAB><id>"
VALID=0      # count of lines with at least five tab-separated fields
while IFS= read -r line || [ -n "$line" ]; do
    tabs=${line//[!$'\t']/}
    [ "${#tabs}" -ge 4 ] || continue
    VALID=$((VALID + 1))
    IFS=$'\t' read -r id cwd title branch last archived _rest <<<"$line"
    [ -n "${id:-}" ] || continue
    case "$(printf '%s' "${archived:-}" | tr '[:upper:]' '[:lower:]')" in true | 1) continue ;; esac
    printf '%s\n%s\n' "${title:-}" "${branch:-}" | tr '[:upper:]' '[:lower:]' |
        sed -E 's/failure.?triage.?loop//g' | grep -Eq 'triage.?loop' || continue
    [ -n "${cwd:-}" ] || continue
    root=$(reduce "$cwd")
    [ "$root" = "$CALLER" ] || continue
    [ "$(slug "$root")" = "$CALLER_SLUG" ] || continue
    MATCHES+=("${last:-}"$'\t'"$id")
done <<<"$INPUT"

# Input that held no usable line is bad input, not an empty result. Say so.
if [ "$VALID" -eq 0 ]; then
    echo "find-triage-loop: no input line had five tab-separated fields, and the input was not JSON. Pass the list_sessions JSON, or one tab-separated line for each session" >&2
    exit 3
fi

[ "${#MATCHES[@]}" -gt 0 ] || exit 0

if [ "${#MATCHES[@]}" -gt 1 ]; then
    echo "chose 1 of ${#MATCHES[@]}" >&2
fi
# Latest first. A tie keeps the earlier input line, because sort -s is stable.
printf '%s\n' "${MATCHES[@]}" | sort -s -r -t $'\t' -k1,1 | head -n 1 | cut -f2
