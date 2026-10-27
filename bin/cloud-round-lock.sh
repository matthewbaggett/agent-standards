#!/usr/bin/env bash
# Keep two scheduled cloud rounds of /triage-loop from running at the same time.
#
# Why: a cloud round runs in a fresh session from a scheduled task. Its scratchpad dies with the
# session, so the ward keeps its state (seen-index, full-read-at, holds.tsv, beds.tsv) in a
# folder that outlives it, such as /mnt/project-files/triage-loop/state/<repo>. A round that
# runs long would meet the next round in that folder, and both would admit the same patients.
# The lock file there names the round that holds it.
#
#   take <dir> [id]   Write the lock, and exit 0. When a lock younger than the limit names
#                     another id, print who holds it and since when, and exit 1. An older lock is
#                     stale: take it over, and say so on stderr.
#   drop <dir> [id]   Remove the lock when it names this id. Exit 0 also when there is no lock.
#   show <dir>        Print the id and the start time of the lock, or `free`.
#
# The id defaults to $CLAUDE_CODE_SESSION_ID. The lock file holds one line: id, tab, start time
# in seconds since the epoch.
#
# Usage: cloud-round-lock.sh take|drop|show <dir> [id]
# env:   CLOUD_ROUND_LOCK_MAX   age in seconds after which a lock is stale. Default 3300 (55 min).
# Exit 0 = done. 1 = another round holds the lock. 64 = usage error.
set -uo pipefail

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

verb="${1:-}"
dir="${2:-}"
id="${3:-${CLAUDE_CODE_SESSION_ID:-}}"
max="${CLOUD_ROUND_LOCK_MAX:-3300}"
[ -n "$dir" ] || usage
case "$max" in '' | *[!0-9]*) usage ;; esac
lock="$dir/lock"

read_lock() { # sets held_id and held_at, or empties both
  held_id=""
  held_at=""
  [ -f "$lock" ] || return 0
  IFS=$'\t' read -r held_id held_at <"$lock" || true
  case "$held_at" in '' | *[!0-9]*) held_at=0 ;; esac
}

case "$verb" in
  take)
    [ -n "$id" ] || usage
    mkdir -p "$dir" || exit 1
    read_lock
    now="$(date +%s)"
    if [ -n "$held_id" ] && [ "$held_id" != "$id" ]; then
      age=$((now - held_at))
      if [ "$age" -lt "$max" ]; then
        echo "cloud-round-lock: held by $held_id since $(date -u -d "@$held_at" +%Y-%m-%dT%H:%M:%SZ)"
        exit 1
      fi
      echo "cloud-round-lock: took over a stale lock of $held_id, $((age / 60)) minutes old" >&2
    fi
    printf '%s\t%s\n' "$id" "$now" >"$lock.$$" && mv -f "$lock.$$" "$lock"
    ;;
  drop)
    [ -n "$id" ] || usage
    read_lock
    if [ "$held_id" = "$id" ]; then rm -f "$lock"; fi
    ;;
  show)
    read_lock
    if [ -n "$held_id" ]; then
      printf '%s\t%s\n' "$held_id" "$(date -u -d "@$held_at" +%Y-%m-%dT%H:%M:%SZ)"
    else
      echo free
    fi
    ;;
  *) usage ;;
esac
exit 0
