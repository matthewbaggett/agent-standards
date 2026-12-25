#!/usr/bin/env bash
# The queue of user interactions that the metatron session works through.
#
# A session that must not block records its question here and goes on. The metatron asks the
# user, records the answer, and tells the session. See skills/dev-metatron/SKILL.md.
#
# The queue is one JSON object on each line, in <git common dir>/metatron/queue.jsonl. Each
# worktree of a repository shares the git common dir, and git never commits it. METATRON_DIR
# names another folder, for a room that spans several repositories.
#
# Usage:
#   metatron.sh add --from <session-id> --ask <text> [--option <text>]... [--recommend <text>]
#                   [--ref <url>] [--urgency low|normal|high] [--guarded]
#   metatron.sh list [open|answered|all]
#   metatron.sh show <id>
#   metatron.sh answer <id> --text <the words of the user>
#   metatron.sh close <id> [--reason <text>]
#   metatron.sh path
#
# `add` prints the id. An `add` with the same text as an open question prints the old id.
# `list` prints open questions first by urgency, then by age: id, state, urgency, from, ask.
# --guarded marks a step that a permission guard holds, so the metatron must run it itself.
#
# Exit codes: 0 done, 1 no such question, 64 usage error, 69 jq is missing or the lock is stuck.
set -uo pipefail

usage() { sed -n '/^# Usage:/,/^#$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2; exit 64; }

command -v jq >/dev/null 2>&1 || { echo "metatron: jq is not installed" >&2; exit 69; }

if [ -n "${METATRON_DIR:-}" ]; then
    dir="$METATRON_DIR"
else
    common=$(git rev-parse --git-common-dir 2>/dev/null) || { echo "metatron: not in a git repository" >&2; exit 64; }
    dir="$(cd "$common" && pwd)/metatron"
fi
queue="$dir/queue.jsonl"

# mkdir is atomic on Linux and macOS. macOS has no flock command.
lock() {
    mkdir -p "$dir" || exit 69
    local i=0
    until mkdir "$dir/lock" 2>/dev/null; do
        i=$((i + 1))
        [ "$i" -lt 100 ] || { echo "metatron: $dir/lock is stuck. Remove it if no metatron command runs." >&2; exit 69; }
        sleep 0.1
    done
    trap 'rmdir "$dir/lock" 2>/dev/null' EXIT
}

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

rows() { [ -f "$queue" ] && cat "$queue"; return 0; }

# Read every row as one list. With `select` on a stream, `jq -e` in jq 1.6 takes its exit code
# from the last row only.
exists() { rows | jq -es --arg id "$1" 'any(.[]; .id == $id)' >/dev/null 2>&1; }

# rewrite <id> <jq filter> [jq args...]: change one row, and keep the others.
rewrite() {
    local id="$1" filter="$2"
    shift 2
    exists "$id" || { echo "metatron: no question $id" >&2; exit 1; }
    jq -c --arg id "$id" "$@" "if .id == \$id then $filter else . end" "$queue" >"$queue.new" &&
        mv "$queue.new" "$queue"
}

cmd="${1:-}"
[ $# -gt 0 ] && shift

case "$cmd" in
add)
    from="" ask="" recommend="" ref="" urgency=normal guarded=false options='[]'
    while [ $# -gt 0 ]; do
        case "$1" in
            --guarded) guarded=true; shift; continue ;;
        esac
        [ $# -ge 2 ] || usage
        case "$1" in
            --from) from="$2" ;;
            --ask) ask="$2" ;;
            --option) options=$(jq -c --arg o "$2" '. + [$o]' <<<"$options") ;;
            --recommend) recommend="$2" ;;
            --ref) ref="$2" ;;
            --urgency) urgency="$2" ;;
            *) usage ;;
        esac
        shift 2
    done
    [ -n "$from" ] && [ -n "$ask" ] || usage
    case "$urgency" in low | normal | high) ;; *) usage ;; esac
    lock
    old=$(rows | jq -r --arg ask "$ask" 'select(.state == "open" and .ask == $ask) | .id' | head -n1)
    if [ -n "$old" ]; then
        echo "$old"
        exit 0
    fi
    last=$(rows | jq -r '.id | ltrimstr("q")' | sort -n | tail -n1)
    id="q$((${last:-0} + 1))"
    jq -nc --arg id "$id" --arg from "$from" --arg ask "$ask" --argjson options "$options" \
        --arg recommend "$recommend" --arg ref "$ref" --arg urgency "$urgency" \
        --argjson guarded "$guarded" --arg at "$(now)" \
        '{id: $id, state: "open", at: $at, from: $from, urgency: $urgency, guarded: $guarded,
          ask: $ask, options: $options, recommend: $recommend, ref: $ref}' >>"$queue"
    echo "$id"
    ;;
list)
    want="${1:-open}"
    case "$want" in open | answered | all) ;; *) usage ;; esac
    rows | jq -rs --arg want "$want" '
        map(select($want == "all" or .state == $want))
        | sort_by([({high: 0, normal: 1, low: 2}[.urgency]), (.id | ltrimstr("q") | tonumber)])
        | .[] | [.id, .state, .urgency, .from, (.ask | gsub("[\t\n]"; " "))] | @tsv'
    ;;
show)
    [ $# -eq 1 ] || usage
    exists "$1" || { echo "metatron: no question $1" >&2; exit 1; }
    rows | jq --arg id "$1" 'select(.id == $id)'
    ;;
answer)
    [ $# -eq 3 ] && [ "$2" = --text ] && [ -n "$3" ] || usage
    lock
    # shellcheck disable=SC2016  # jq reads these variables, not the shell.
    rewrite "$1" '.state = "answered" | .answer = $text | .answered_at = $at' --arg text "$3" --arg at "$(now)"
    ;;
close)
    [ $# -eq 1 ] || { [ $# -eq 3 ] && [ "$2" = --reason ]; } || usage
    lock
    # shellcheck disable=SC2016  # jq reads these variables, not the shell.
    rewrite "$1" '.state = "closed" | .reason = $reason' --arg reason "${3:-}"
    ;;
path)
    echo "$queue"
    ;;
*)
    usage
    ;;
esac
