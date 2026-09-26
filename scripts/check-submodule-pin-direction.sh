#!/usr/bin/env bash
# Check that every submodule gitlink this diff touches moved forward, never backwards.
#
# VCS.md's "Submodule pins can go backwards without a conflict": a long-lived branch
# merging main can revert a submodule pin without saying so, because only one side moved
# the gitlink so there is nothing to conflict. This script is the check that section asks
# you to run by hand, turned into a gate — see
# docs/Topics/VCS.md#submodule-pins-can-go-backwards-without-a-conflict.
#
# agent-standards itself has no submodules (it IS the submodule other repos add), so on
# this repo the check always reports "nothing to check" — it exists here as the reference
# implementation a consuming project's own CI copies, not because agent-standards needs it.
#
# Usage: scripts/check-submodule-pin-direction.sh [<base>] [<head>]
#   <base> defaults to origin/main, <head> defaults to HEAD.
# Exit 0 = every touched pin is a forward move (or none were touched). 1 = a pin moved
# backwards. 2 = a pin's direction can't be determined (diverged history).

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

base="${1:-origin/main}"
head="${2:-HEAD}"

if [ ! -f .gitmodules ]; then
  echo "check-submodule-pin-direction: no .gitmodules in this repo, nothing to check."
  exit 0
fi

mapfile -t paths < <(git config -f .gitmodules --get-regexp path | awk '{print $2}')

fail=0

for path in "${paths[@]}"; do
  changed="$(git diff --name-only "${base}...${head}" -- "$path")"
  [ -n "$changed" ] || continue

  old_sha="$(git rev-parse "${base}:${path}" 2>/dev/null || true)"
  new_sha="$(git rev-parse "${head}:${path}" 2>/dev/null || true)"

  if [ -z "$old_sha" ] || [ -z "$new_sha" ]; then
    echo "SKIP $path — could not resolve gitlink on one side (added/removed submodule?)"
    continue
  fi

  if [ "$old_sha" = "$new_sha" ]; then
    continue
  fi

  if ! git -C "$path" cat-file -e "$old_sha" 2>/dev/null || \
     ! git -C "$path" cat-file -e "$new_sha" 2>/dev/null; then
    echo "SKIP $path — submodule not initialized locally (run 'git submodule update --init'), can't check ancestry"
    continue
  fi

  if git -C "$path" merge-base --is-ancestor "$old_sha" "$new_sha"; then
    echo "OK $path: $old_sha -> $new_sha (forward)"
  elif git -C "$path" merge-base --is-ancestor "$new_sha" "$old_sha"; then
    echo "BACKWARDS $path: $old_sha -> $new_sha — this pin went backwards, see VCS.md#submodule-pins-can-go-backwards-without-a-conflict"
    fail=1
  else
    echo "DIVERGED $path: $old_sha -> $new_sha — neither commit is an ancestor of the other, needs a human decision"
    fail=2
  fi
done

if [ "$fail" -eq 0 ]; then
  echo "check-submodule-pin-direction: no backwards pin moves."
fi

exit "$fail"
