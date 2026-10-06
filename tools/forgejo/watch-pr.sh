#!/usr/bin/env bash
# Canonical copy: agent-standards/tools/forgejo/watch-pr.sh. Symlink it into a consuming project
# as `bin/watch-pr.sh`. See agent-standards/docs/Topics/VCS.md, section "Watch it with the
# script".
#
# Watch a Forgejo pull request until its CI and its merge state both settle.
#
# Why: the desktop app's Auto-fix reads a pull request through `gh`. It can't bind a Forgejo
# pull request. So nothing wakes the session when a check goes red or when main moves. This
# script does that job. Run it in the background, or under Monitor, right after
# `tea pulls create`.
#
# Each poll reads the live head sha, so a push during the watch moves the watch with it. The
# script prints one line each time the state changes, and one RESULT line at the end.
#
# The conflict check runs `git merge-tree` on the pull request's head and its base branch. It
# doesn't trust the API: this Forgejo returns `conflicted_files: null` for a real conflict.
#
# The script also reads the base branch's protection rule, when the token can. A required
# check that has no status yet counts as pending, not as green.
#
# Tools: the script sources forgejo-lib.sh, as every script of the pack does. Each API read tries
# `tea api`, then `curl --netrc`. `fj` has no raw API. FORGEJO_TOOL=tea|curl forces one tool, and
# FORGEJO_TOOL=fj exits 69. The script prints `forgejo: tool=<x>` on stderr, once, next to the
# RESULT line. The host comes from the remote that --remote names, or from FORGEJO_HOST.
# The check list is the newest status of each context, read from the full list of statuses.
#
# The script writes its pid to `<git common dir>/watch-pr-<index>.pid` and removes the file when it
# ends. A session restart kills a watcher and leaves the file behind. `--status` tells a live
# watcher from a dead one, so a patrol can restart the missing ones. A second watcher of the
# same index refuses to start (exit 5).
#
# Usage: watch-pr.sh <index> [--repo owner/name] [--remote name] [--interval seconds] [--timeout seconds]
#        watch-pr.sh <index> --status    (exit 0 = a watcher is alive, exit 1 = none is)
# Exit 0  = every check passed, every required check is present, and no conflict.
# Exit 1  = a check failed, or a read failed.
# Exit 2  = the pull request conflicts with its base branch.
# Exit 3  = the pull request is closed or merged.
# Exit 4  = the timeout came first.
# Exit 5  = another watcher of this index is alive.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

index=""
repo=""
remote="origin"
interval=30
timeout=3600
status_only=false

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:?}"; shift 2 ;;
    --remote) remote="${2:?}"; shift 2 ;;
    --interval) interval="${2:?}"; shift 2 ;;
    --timeout) timeout="${2:?}"; shift 2 ;;
    --status) status_only=true; shift ;;
    -*) usage ;;
    *) [ -z "$index" ] || usage; index="$1"; shift ;;
  esac
done
[[ "$index" =~ ^[0-9]+$ ]] || usage

# The pid file lives in the shared git dir, so every worktree of the repository sees it. A killed
# watcher leaves the file behind, with a pid that no process holds. That is how a patrol finds a
# watcher that a session restart killed.
common_dir="$(git rev-parse --path-format=absolute --git-common-dir)"
pidfile="$common_dir/watch-pr-$index.pid"
live_pid() {
  local pid
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null && echo "$pid"
}

if [ "$status_only" = true ]; then
  if pid="$(live_pid)"; then
    echo "watching #$index pid=$pid"
    exit 0
  fi
  echo "not watching #$index"
  exit 1
fi

if pid="$(live_pid)" && [ "$pid" != "$$" ]; then
  echo "watch-pr: #$index already has a watcher, pid $pid" >&2
  exit 5
fi

forgejo_resolve_repo "$repo" "$remote"

base_ref="refs/watch-pr/$index/base"
head_ref="refs/watch-pr/$index/head"
cleanup() {
  git update-ref -d "$base_ref" 2>/dev/null || true
  git update-ref -d "$head_ref" 2>/dev/null || true
  # Remove the pid file only when it still holds this watcher's pid.
  [ "$(cat "$pidfile" 2>/dev/null || true)" != "$$" ] || rm -f "$pidfile"
}
printf '%s\n' "$$" >"$pidfile"
trap cleanup EXIT

finish() {
  echo "RESULT: $2"
  forgejo_tool_line
  exit "$1"
}

# Prints the conflicted files, one on each line. Prints nothing for a clean merge.
conflicts() {
  local base="$1" out status
  # An empty --refmap stops git from also updating refs/remotes/<remote>/<base>. Two watchers
  # at once, or a git fetch in another shell, then can't fight over that ref's lock.
  git fetch -q --refmap= --no-write-fetch-head "$remote" \
    "+refs/heads/$base:$base_ref" "+refs/pull/$index/head:$head_ref"
  set +e
  out="$(git merge-tree --write-tree --name-only --no-messages "$base_ref" "$head_ref")"
  status=$?
  set -e
  case "$status" in
    0) ;;
    1) sed 1d <<<"$out" ;;
    *) echo "watch-pr: git merge-tree failed (exit $status)" >&2; exit "$status" ;;
  esac
}

start=$(date +%s)
last=""
while :; do
  # Call the lib reads without a subshell, so FORGEJO_USED keeps the tool for the tool line.
  forgejo_api "repos/$FORGEJO_REPO/pulls/$index"
  pr="$FORGEJO_BODY"
  state="$(jq -r '.state' <<<"$pr")"
  if [ "$state" != "open" ]; then
    if [ "$(jq -r '.merged' <<<"$pr")" = true ]; then state="merged"; fi
    finish 3 "the pull request is $state"
  fi
  sha="$(jq -r '.head.sha' <<<"$pr")"
  base="$(jq -r '.base.ref' <<<"$pr")"

  forgejo_status_rows "$sha"
  statuses="$FORGEJO_BODY"
  # A token without admin rights on the repo can't read the rule, and an unprotected branch has
  # none. Then no check counts as required. The lib ends a failed read with `exit`, so the read
  # runs in a subshell, and the fallback sits outside it. Otherwise a failed read ends the watch.
  required="$( { forgejo_api "repos/$FORGEJO_REPO/branch_protections/$base" \
    && jq -r '.status_check_contexts // [] | .[]' <<<"$FORGEJO_BODY"; } 2>/dev/null)" || required=""

  total=$(jq 'length' <<<"$statuses")
  pending=$(jq '[.[] | select(.status == "pending")] | length' <<<"$statuses")
  failed="$(jq -r '.[] | select(.status == "failure" or .status == "error") | "  \(.context)  \(.target_url // "")"' <<<"$statuses")"
  failed_count=0
  [ -z "$failed" ] || failed_count=$(wc -l <<<"$failed" | tr -d ' ')

  missing=""
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    found=false
    while IFS= read -r ctx; do
      # shellcheck disable=SC2053 # $pattern is a glob on purpose, the same way Forgejo reads it.
      if [[ "$ctx" == $pattern ]]; then found=true; break; fi
    done < <(jq -r '.[].context' <<<"$statuses")
    $found || missing+="  $pattern"$'\n'
  done <<<"$required"

  conflicted="$(conflicts "$base")"

  merge="clean"
  [ -z "$conflicted" ] || merge="conflict"
  if [ -n "$failed" ]; then ci="failed"
  elif [ "$total" -eq 0 ] || [ "$pending" -gt 0 ] || [ -n "$missing" ]; then ci="pending"
  else ci="green"; fi

  line="head=${sha:0:7} ci=$ci ($((total - pending))/$total done, $failed_count failed) merge=$merge"
  if [ "$line" != "$last" ]; then
    echo "$(date -u +%FT%TZ) #$index $line"
    last="$line"
  fi

  if [ -n "$conflicted" ]; then
    echo "Conflicted files:"
    echo "  ${conflicted//$'\n'/$'\n'  }"
    finish 2 "the pull request conflicts with $base"
  fi
  if [ -n "$failed" ]; then
    echo "Failed checks:"
    echo "$failed"
    finish 1 "a check failed"
  fi
  if [ "$ci" = "green" ]; then
    finish 0 "every check passed and the pull request merges cleanly"
  fi

  if [ $(( $(date +%s) - start )) -ge "$timeout" ]; then
    if [ -n "$missing" ]; then
      echo "Required checks with no status:"
      printf '%s' "$missing"
    fi
    finish 4 "timeout after ${timeout}s"
  fi
  sleep "$interval"
done
