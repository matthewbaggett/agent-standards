#!/usr/bin/env bash
# Print the id of the one triage-loop session that runs in the caller's project. Print nothing
# when none matches.
#
# Usage: bin/find-triage-loop.sh [project-root] < sessions.tsv
#
# project-root defaults to `git rev-parse --show-toplevel` of the current directory.
# A path under <root>/.claude/worktrees/<name> reduces to <root>.
#
# stdin has one candidate session on each line, with five or six tab-separated fields:
#   id, cwd, title, branch, lastActivityAt, isArchived
# The caller gets them from `mcp__ccd_session_mgmt__list_sessions`. This script can't call
# the session tools. The sixth field is optional. A line with five fields counts as not
# archived.
#
# A candidate matches when ALL hold:
#   1. its title or branch matches /triage.?loop/i, and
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

MATCHES=()   # each entry is "<lastActivityAt><TAB><id>"
while IFS=$'\t' read -r id cwd title branch last archived _rest; do
    [ -n "${id:-}" ] || continue
    case "$(printf '%s' "${archived:-}" | tr '[:upper:]' '[:lower:]')" in true | 1) continue ;; esac
    printf '%s\n%s\n' "${title:-}" "${branch:-}" | grep -Eiq 'triage.?loop' || continue
    [ -n "${cwd:-}" ] || continue
    root=$(reduce "$cwd")
    [ "$root" = "$CALLER" ] || continue
    [ "$(slug "$root")" = "$CALLER_SLUG" ] || continue
    MATCHES+=("${last:-}"$'\t'"$id")
done

[ "${#MATCHES[@]}" -gt 0 ] || exit 0

if [ "${#MATCHES[@]}" -gt 1 ]; then
    echo "chose 1 of ${#MATCHES[@]}" >&2
fi
# Latest first. A tie keeps the earlier input line, because sort -s is stable.
printf '%s\n' "${MATCHES[@]}" | sort -s -r -t $'\t' -k1,1 | head -n 1 | cut -f2
