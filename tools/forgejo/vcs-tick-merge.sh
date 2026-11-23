#!/usr/bin/env bash
# Merge the green pull requests of a repo, with no model in the loop.
#
# Answers: which open pull requests merge now, and which need a person or a model? See
# docs/Topics/Forgejo-Scripts.md.
#
# For each open pull request the script reads the live state with vcs-pr-status.sh. It merges, with
# `vcs-pr.sh merge`, each pull request that is open, not a draft, mergeable, based on `main`, and
# has the CI word `success` on its head commit. After each merge it runs `git fetch origin main`
# and `git merge-base --is-ancestor <head> origin/main`, to prove the head commit landed.
#
# MERGING IS A WRITE. The consuming repo's own merge grant covers it. A repo with no merge grant
# must run the script with --dry-run only.
#
# Output: one line per pull request that needs attention, `<WORD> <n> <head-sha>`. When nothing
# needs attention, the one line `QUIET`.
#   MERGED                 merged, and the head commit is on origin/main.
#   MERGED-BUT-NOT-LANDED  the merge call succeeded, but the head commit is not on origin/main.
#   MERGE-FAILED           the merge call failed, and the head commit is not on origin/main.
#   RED                    not a draft, and CI is `failure`.
#   NOT-MERGEABLE          not a draft, CI is not `failure`, and the server says not mergeable.
#                          The line ends with `ci=<word>`.
#   DRAFT-GREEN            a draft with CI `success`.
#   DRAFT-RED              a draft with CI `failure`.
#   WOULD-MERGE            with --dry-run only: the pull request would merge. Nothing merged.
# A pending, green, non-main-base pull request prints nothing.
#
# The script runs in the git checkout of the current directory. It does not `cd`.
#
# Usage: forgejo-tick-merge.sh [--dry-run] [--repo owner/name]
# Exit 0  = it ran. The lines say what happened. A failed merge is a line, not an exit code.
# Exit 1  = the list of pull requests could not be read.
# Exit 64 = usage error.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

# The `vcs` binary does this job: `vcs pr tick`. Use it when it is on the PATH (or $VCS_BIN names
# it) and $VCS_TOKEN is set, because the binary reads its token only from that variable. Without
# either, the Bash body below runs, with the same output and exit codes.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -n "${VCS_TOKEN:-}" ]; then
  exec "$vcs_bin" pr tick "$@"
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

dry=0
repo_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1; shift ;;
    --repo) [ $# -ge 2 ] || usage; repo_args=(--repo "$2"); shift 2 ;;
    *) usage ;;
  esac
done

# Read the list once. Columns: index, title, head, base, ...
if ! list="$("$here/vcs-pr-list.sh" --state open "${repo_args[@]}" 2>/dev/null)"; then
  echo "vcs-tick-merge: could not list the open pull requests" >&2
  exit 1
fi

landed() { # <sha>: is the head commit on origin/main now?
  git fetch origin main -q 2>/dev/null || true
  git merge-base --is-ancestor "$1" origin/main 2>/dev/null
}

attn=0
say() { echo "$*"; attn=1; }

# Swap each tab for the unit separator first. A tab is white space to `read`, and it would merge
# the empty columns, such as conflicted_files, and shift every later field.
while IFS=$'\037' read -r n _ _ base _; do
  [[ "$n" =~ ^[0-9]+$ ]] || continue
  row="$("$here/vcs-pr-status.sh" "$n" "${repo_args[@]}" 2>/dev/null | head -1 || true)"
  [ -n "$row" ] || continue
  IFS=$'\037' read -r state draft mergeable _ ci sha _ <<<"$(tr '\t' '\037' <<<"$row")"
  [ "$state" = open ] || continue
  if [ "$draft" = true ]; then
    [ "$ci" = success ] && say "DRAFT-GREEN $n $sha"
    [ "$ci" = failure ] && say "DRAFT-RED $n $sha"
    continue
  fi
  if [ "$ci" = failure ]; then say "RED $n $sha"; continue; fi
  if [ "$mergeable" != true ]; then say "NOT-MERGEABLE $n $sha ci=$ci"; continue; fi
  [ "$ci" = success ] && [ "$base" = main ] || continue
  if [ "$dry" -eq 1 ]; then say "WOULD-MERGE $n $sha"; continue; fi
  if "$here/vcs-pr.sh" merge "$n" "${repo_args[@]}" >/dev/null 2>&1; then
    if landed "$sha"; then say "MERGED $n $sha"; else say "MERGED-BUT-NOT-LANDED $n $sha"; fi
  elif landed "$sha"; then
    say "MERGED $n $sha"
  else
    say "MERGE-FAILED $n $sha"
  fi
done <<<"$(tr '\t' '\037' <<<"$list")"

[ "$attn" -eq 1 ] || echo QUIET
exit 0
