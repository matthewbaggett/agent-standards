#!/usr/bin/env bash
# Reads and writes the project state file. The file is YAML, excluded from git, and lives in the
# workroot (the main checkout). Every worktree gets a symlink to it.
#
# Skills, hooks, and startup scripts call this script. They never edit the file by hand.
# See docs/Topics/Worktree-Fleet.md#the-project-state-file for the schema.
#
# Usage:  bin/project-state.sh path                 print the state file path
#         bin/project-state.sh init                 create the file when missing, and exclude it
#         bin/project-state.sh get <key>            print the value. Exit 1 when the key is unset
#         bin/project-state.sh set <key> <value>    write one key under the lock
#         bin/project-state.sh unset <key>          remove one key under the lock
#         bin/project-state.sh list                 print every key as <key>TAB<value>
#         bin/project-state.sh validate             check the file. See the exit codes below
#         bin/project-state.sh schema               print the known keys with type and writer
#         bin/project-state.sh claim <key> <secs>   take a lock key for <secs> seconds. Exit 1 when held
#         bin/project-state.sh checklist-finish <cadence> <ok|findings|failed>
#                                                   record the end of a checklist run. See below
# Run it from any path inside the project, or from any worktree.
#
# Format: one flat key per line, `dotted.key: "value"`. Every value is a double-quoted string on
# one line, except schema_version, which is a bare integer. A dotted key is a plain YAML key, so
# any YAML reader loads the file. Keys under `x.` are free for a project's own use. Any other key
# must appear in the schema, and `set` checks its value.
#
# `claim` is a test-and-set. Under the write lock it reads a time key. When the key is unset or
# its time has passed, it writes now + <secs> and exits 0. Otherwise it exits 1 and writes
# nothing. A checklist run uses it as its lock, so two sessions never start the same cadence.
# `checklist-finish` ends a run. It writes checklist.<cadence>.last_finished and .last_result,
# and removes the lock key. It writes .last_run for ok and findings only. A failed run leaves
# .last_run alone, so a failed run does not reset the clock.
#
# Writes take a lock (a directory next to the file) and replace the file by rename. A reader
# never sees half a file. A lock held by a dead process is taken over.
#
# env:    AGENT_STANDARDS_STATE_NAME  file name in the workroot. Default: .agent-standards-state.yml
#         AGENT_STANDARDS_STATE_FILE  full path. Overrides the workroot lookup. Used by tests.
#         STATE_LOCK_TRIES            lock attempts, 0.1 second apart. Default: 300.
# Exit:   0 ok. 1 unset key, or a malformed file (validate). 2 usage error, bad key, or bad value.
#         3 missing file (validate). 4 stale schema (validate). 5 lock timeout.
set -euo pipefail

# The installer may link this script into .claude/hooks/. Follow the link to find the helpers.
SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
# shellcheck source=bin/worktree-common.sh
. "$HERE/worktree-common.sh"

SCHEMA_VERSION=1
STATE_NAME=${AGENT_STANDARDS_STATE_NAME:-.agent-standards-state.yml}
STATE_LOCK_TRIES=${STATE_LOCK_TRIES:-300}

# The schema. Columns: key, type, writer, meaning. The types are int, time (UTC, ISO 8601),
# and string, or an enum written as a|b.
schema_rows() {
    cat <<'EOF'
schema_version	int	project-state.sh	Version of this schema. Written by init
created	time	project-state.sh	When init made the file
updated	time	project-state.sh	Last write. Set on every set and unset
working_agreement.mode	ask-permission|pr	install, self-check	The working agreement mode of the project
agent_standards.version_read	string	startup check	The agent-standards version a session last read
self_check.last_run	time	self-check	When the last self-check ran
self_check.result	ok|faults	self-check	The outcome of the last self-check
checklist.hourly.last_run	time	checklist run	When the hourly checklist last finished with ok or findings
checklist.daily.last_run	time	checklist run	When the daily checklist last finished with ok or findings
checklist.weekly.last_run	time	checklist run	When the weekly checklist last finished with ok or findings
checklist.monthly.last_run	time	checklist run	When the monthly checklist last finished with ok or findings
checklist.hourly.last_finished	time	checklist run	When an hourly run last ended, even a failed run
checklist.daily.last_finished	time	checklist run	When a daily run last ended, even a failed run
checklist.weekly.last_finished	time	checklist run	When a weekly run last ended, even a failed run
checklist.monthly.last_finished	time	checklist run	When a monthly run last ended, even a failed run
checklist.hourly.last_result	ok|findings|failed	checklist run	The outcome of the last hourly run
checklist.daily.last_result	ok|findings|failed	checklist run	The outcome of the last daily run
checklist.weekly.last_result	ok|findings|failed	checklist run	The outcome of the last weekly run
checklist.monthly.last_result	ok|findings|failed	checklist run	The outcome of the last monthly run
checklist.hourly.lock_until	time	startup check	A run holds the hourly lock until this time
checklist.daily.lock_until	time	startup check	A run holds the daily lock until this time
checklist.weekly.lock_until	time	startup check	A run holds the weekly lock until this time
checklist.monthly.lock_until	time	startup check	A run holds the monthly lock until this time
EOF
}

usage() {
    sed -n '/^# Usage:/,/^# Run it/p' "$SRC" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

# Print the state file path. Resolve it from the workroot, never from a worktree symlink.
state_file() {
    local root
    if [ -n "${AGENT_STANDARDS_STATE_FILE:-}" ]; then
        printf '%s' "$AGENT_STANDARDS_STATE_FILE"
        return 0
    fi
    root=$(repo_root "${CLAUDE_PROJECT_DIR:-$PWD}") || die "not inside a git repository"
    printf '%s/%s' "$root" "$STATE_NAME"
}

valid_key() { printf '%s' "$1" | grep -Eq '^[a-z][a-z0-9_]*(\.[a-z0-9_]+)*$'; }

# Check a value against its schema type. A key under x. takes any one-line string.
check_value() {
    local key=$1 val=$2 type
    case $key in x.*) return 0 ;; esac
    type=$(schema_rows | awk -F'\t' -v k="$key" '$1 == k { print $2 }')
    [ -n "$type" ] || { log "project-state: unknown key '$key'. Use x.<name> for your own keys."; return 2; }
    case $type in
        int)    printf '%s' "$val" | grep -Eq '^[0-9]+$' || { log "project-state: '$key' takes an integer"; return 2; } ;;
        time)   printf '%s' "$val" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' \
                    || { log "project-state: '$key' takes a UTC time such as 2026-10-24T09:00:00Z"; return 2; } ;;
        string) ;;
        *)      case "|$type|" in *"|$val|"*) ;; *) log "project-state: '$key' takes one of: ${type//|/, }"; return 2 ;; esac ;;
    esac
}

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# Seconds since the epoch for a UTC time such as 2026-10-24T09:00:00Z. GNU date, then BSD date.
to_epoch() {
    date -u -d "$1" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null
}

# The UTC time for a number of seconds since the epoch.
from_epoch() {
    date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ
}

# --- The lock ------------------------------------------------------------------

LOCK_DIR=""
release_lock() { [ -z "$LOCK_DIR" ] || { rm -rf "$LOCK_DIR"; LOCK_DIR=""; }; }

take_lock() {
    local dir="$1.lock" i holder
    for (( i = 0; i < STATE_LOCK_TRIES; i++ )); do
        if mkdir "$dir" 2>/dev/null; then
            printf '%s\n' "$$" >"$dir/pid"
            LOCK_DIR=$dir
            trap release_lock EXIT
            return 0
        fi
        holder=$(cat "$dir/pid" 2>/dev/null || true)
        if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
            # The holder died. Take over under a second lock, and read the holder again
            # under it. Without this, a slow writer removes the live lock of a new holder.
            if mkdir "$dir.reap" 2>/dev/null; then
                [ "$(cat "$dir/pid" 2>/dev/null || true)" != "$holder" ] || rm -rf "$dir"
                rmdir "$dir.reap"
                continue
            fi
        fi
        sleep 0.1
    done
    log "project-state: could not take the lock $dir"
    exit 5
}

# --- Reading ---------------------------------------------------------------------

# Print "key<TAB>value" for each entry. Skips comments and blank lines. A line that is not an
# entry prints as "!<TAB>line", so validate can name it.
parse() {
    awk '
        /^[[:space:]]*(#|$)/ { next }
        match($0, /^[a-z][a-z0-9_]*(\.[a-z0-9_]+)*: /) {
            key = substr($0, 1, RLENGTH - 2)
            raw = substr($0, RLENGTH + 1)
            if (raw ~ /^[0-9]+$/) { print key "\t" raw; next }
            if (raw ~ /^".*"$/) {
                raw = substr(raw, 2, length(raw) - 2)
                out = ""
                n = length(raw)
                for (i = 1; i <= n; i++) {
                    c = substr(raw, i, 1)
                    if (c == "\\" && i < n) { i++; c = substr(raw, i, 1) }
                    else if (c == "\"") { print "!\t" $0; next }
                    out = out c
                }
                print key "\t" out
                next
            }
        }
        { print "!\t" $0 }
    ' "$1"
}

# --- Writing ---------------------------------------------------------------------

quote() {
    local v=$1
    v=${v//\\/\\\\}
    v=${v//\"/\\\"}
    printf '"%s"' "$v"
}

# Replace or drop one key and write the file by rename. $1 file, $2 key, $3 value, $4 drop to remove.
rewrite() {
    local file=$1 key=$2 val=$3 drop=${4:-} tmp line k entry found=0
    tmp=$(mktemp "$file.tmp.XXXXXX")
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            k=${line%%:*}
            if [ "$k" = "$key" ] && [ "${line#"$k":}" != "$line" ]; then
                found=1
                [ -z "$drop" ] || continue
                entry=$(entry_line "$key" "$val")
                printf '%s\n' "$entry" >>"$tmp"
            else
                printf '%s\n' "$line" >>"$tmp"
            fi
        done <"$file"
    fi
    if [ "$found" -eq 0 ] && [ -z "$drop" ]; then
        printf '%s\n' "$(entry_line "$key" "$val")" >>"$tmp"
    fi
    mv "$tmp" "$file"
}

entry_line() {
    if [ "$1" = schema_version ]; then printf '%s: %s' "$1" "$2"; else printf '%s: %s' "$1" "$(quote "$2")"; fi
}

header() {
    printf '%s\n' \
        "# agent-standards project state. Excluded from git. Do not edit by hand." \
        "# Read and write it with bin/project-state.sh. Schema: docs/Topics/Worktree-Fleet.md."
}

# Add the file to the exclude list that all worktrees share.
exclude_state() {
    local root common ex
    root=$(dirname "$(state_file)")
    common=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
    ex="$common/info/exclude"
    mkdir -p "$common/info"
    grep -qxF "/$STATE_NAME" "$ex" 2>/dev/null || printf '%s\n' "/$STATE_NAME" >>"$ex"
}

cmd_init() {
    local file
    file=$(state_file)
    take_lock "$file"
    if [ ! -f "$file" ]; then
        header >"$file"
        rewrite "$file" schema_version "$SCHEMA_VERSION"
        rewrite "$file" created "$(now)"
        log "project-state: created $file"
    fi
    exclude_state
    release_lock
    printf '%s\n' "$file"
}

cmd_set() {
    local file key=$1 val=$2
    valid_key "$key" || { log "project-state: bad key '$key'"; exit 2; }
    [ "$key" != schema_version ] || { log "project-state: schema_version is not settable"; exit 2; }
    case $val in *$'\n'*) log "project-state: a value holds one line"; exit 2 ;; esac
    check_value "$key" "$val" || exit 2
    file=$(state_file)
    [ -f "$file" ] || cmd_init >/dev/null
    take_lock "$file"
    rewrite "$file" "$key" "$val"
    rewrite "$file" updated "$(now)"
    release_lock
}

cmd_claim() {
    local key=$1 secs=$2 file held until
    valid_key "$key" || { log "project-state: bad key '$key'"; exit 2; }
    printf '%s' "$secs" | grep -Eq '^[0-9]+$' || { log "project-state: claim takes a number of seconds"; exit 2; }
    [ "$(schema_rows | awk -F'\t' -v k="$key" '$1 == k { print $2 }')" = time ] \
        || { log "project-state: claim takes a key of type time"; exit 2; }
    file=$(state_file)
    [ -f "$file" ] || cmd_init >/dev/null
    take_lock "$file"
    held=$(parse "$file" | awk -F'\t' -v k="$key" '$1 == k { print $2; exit }')
    if [ -n "$held" ]; then
        until=$(to_epoch "$held" || true)
        if [ -n "$until" ] && [ "$until" -gt "$(date -u +%s)" ]; then
            release_lock
            exit 1
        fi
    fi
    rewrite "$file" "$key" "$(from_epoch $(( $(date -u +%s) + secs )))"
    rewrite "$file" updated "$(now)"
    release_lock
}

cmd_checklist_finish() {
    local c=$1 result=$2 file t
    case $c in hourly | daily | weekly | monthly) ;; *) log "project-state: cadence is hourly, daily, weekly, or monthly"; exit 2 ;; esac
    case $result in ok | findings | failed) ;; *) log "project-state: result is ok, findings, or failed"; exit 2 ;; esac
    file=$(state_file)
    [ -f "$file" ] || cmd_init >/dev/null
    t=$(now)
    take_lock "$file"
    rewrite "$file" "checklist.$c.last_finished" "$t"
    rewrite "$file" "checklist.$c.last_result" "$result"
    [ "$result" = failed ] || rewrite "$file" "checklist.$c.last_run" "$t"
    rewrite "$file" "checklist.$c.lock_until" "" drop
    rewrite "$file" updated "$t"
    release_lock
}

cmd_unset() {
    local file key=$1
    valid_key "$key" || { log "project-state: bad key '$key'"; exit 2; }
    file=$(state_file)
    [ -f "$file" ] || exit 0
    take_lock "$file"
    rewrite "$file" "$key" "" drop
    rewrite "$file" updated "$(now)"
    release_lock
}

cmd_get() {
    local file out
    valid_key "$1" || { log "project-state: bad key '$1'"; exit 2; }
    file=$(state_file)
    [ -f "$file" ] || exit 1
    out=$(parse "$file" | awk -F'\t' -v k="$1" '$1 == k { sub(/^[^\t]*\t/, ""); print; found = 1; exit } END { exit !found }') || exit 1
    printf '%s\n' "$out"
}

cmd_validate() {
    local file bad ver
    file=$(state_file)
    [ -f "$file" ] || { log "project-state: missing $file. Run: bin/project-state.sh init"; exit 3; }
    [ ! -L "$file" ] || [ -e "$file" ] || { log "project-state: $file is a broken link"; exit 3; }
    bad=$(parse "$file" | awk -F'\t' '$1 == "!" { print "line not a key: " $2 }')
    if [ -n "$bad" ]; then
        log "project-state: malformed $file"
        printf '%s\n' "$bad" >&2
        exit 1
    fi
    ver=$(cmd_get schema_version 2>/dev/null || true)
    if [ -z "$ver" ]; then
        log "project-state: malformed $file. schema_version is missing"
        exit 1
    fi
    if [ "$ver" != "$SCHEMA_VERSION" ]; then
        log "project-state: stale schema $ver in $file. This script knows $SCHEMA_VERSION"
        exit 4
    fi
}

[ $# -ge 1 ] || usage
cmd=$1
shift
case $cmd in
    path)     [ $# -eq 0 ] || usage; state_file; printf '\n' ;;
    init)     [ $# -eq 0 ] || usage; cmd_init ;;
    get)      [ $# -eq 1 ] || usage; cmd_get "$1" ;;
    set)      [ $# -eq 2 ] || usage; cmd_set "$1" "$2" ;;
    unset)    [ $# -eq 1 ] || usage; cmd_unset "$1" ;;
    list)     [ $# -eq 0 ] || usage; f=$(state_file); [ ! -f "$f" ] || parse "$f" | awk -F'\t' '$1 != "!"' ;;
    validate) [ $# -eq 0 ] || usage; cmd_validate ;;
    schema)   [ $# -eq 0 ] || usage; schema_rows ;;
    claim)    [ $# -eq 2 ] || usage; cmd_claim "$1" "$2" ;;
    checklist-finish) [ $# -eq 2 ] || usage; cmd_checklist_finish "$1" "$2" ;;
    *)        usage ;;
esac
