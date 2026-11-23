#!/usr/bin/env bash
# Mark a pull request that the pr-patrol heals, and clear the mark when the healing is over.
#
# Answers: which pull requests does a worker heal right now, and which marks are stale? See
# docs/Topics/Forgejo-Scripts.md.
#
# The mark is a red label, `➕healing` by default. $VCS_HEAL_LABEL changes the name. The script
# builds on vcs-label.sh, vcs-issue.sh, and vcs-pr-list.sh, so it lints and chooses tools as they
# do.
#
# Output, tab-separated, no header:
#   ensure   created or exists
#   add      ok
#   remove   ok, or absent when the pull request had no mark
#   sweep    one row for each mark cleared: cleared, index, reason. The reason is `no-worker`,
#            `healthy`, or `closed`. No row means every mark is live.
#
# Rules the patrol follows:
#   - Put the mark on at the start of a heal (`add`).
#   - Take it off when the heal stops, however it stops (`remove`).
#   - A pass of the patrol runs `sweep --live <indexes>`. <indexes> is the comma-separated list of
#     pull requests that a live worker owns now. A marked pull request outside the list loses its
#     mark. So does a marked pull request whose CI is `success` and that is mergeable.
#
# Usage: vcs-heal-label.sh ensure [--repo owner/name]
#        vcs-heal-label.sh add <pr> [--repo owner/name]
#        vcs-heal-label.sh remove <pr> [--repo owner/name]
#        vcs-heal-label.sh sweep --live <n,n,...|none> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = a call failed.
# Exit 64 = usage error.
# Other exit codes pass through from the scripts it calls.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

# The `vcs` binary does this job: `vcs pr heal`. Use it when it is on the PATH (or $VCS_BIN names
# it) and $VCS_TOKEN is set, because the binary reads its token only from that variable. Without
# either, the Bash body below runs, with the same output and exit codes.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -n "${VCS_TOKEN:-}" ]; then
  exec "$vcs_bin" pr heal "$@"
fi

LABEL="${VCS_HEAL_LABEL:-➕healing}"
COLOR="${VCS_HEAL_COLOR:-d73a4a}"
DESC="A worker heals this pull request now"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in ensure | add | remove | sweep) ;; *) usage ;; esac

repo=()
live=""
have_live=0
pr=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo=(--repo "$2"); shift 2 ;;
    --live) [ "$verb" = sweep ] && [ $# -ge 2 ] || usage; live="$2"; have_live=1; shift 2 ;;
    -*) usage ;;
    *) [ -z "$pr" ] || usage; pr="$1"; shift ;;
  esac
done
case "$verb" in
  ensure) [ -z "$pr" ] || usage ;;
  add | remove) [[ "$pr" =~ ^[0-9]+$ ]] || usage ;;
  sweep) [ -z "$pr" ] && [ "$have_live" -eq 1 ] && [[ "$live" =~ ^(none|[0-9]+(,[0-9]+)*)$ ]] || usage ;;
esac

ensure() {
  local rows
  rows="$("$here/vcs-label.sh" list ${repo[@]+"${repo[@]}"})"
  if awk -F'\t' -v n="$LABEL" '$2 == n { f = 1 } END { exit !f }' <<<"$rows"; then
    echo exists
  else
    "$here/vcs-label.sh" create "$LABEL" "$COLOR" --desc "$DESC" ${repo[@]+"${repo[@]}"} >/dev/null
    echo created
  fi
}

# marked <pr>: succeed when the pull request carries the mark now.
marked() {
  "$here/vcs-pr-list.sh" --state all --label "$LABEL" ${repo[@]+"${repo[@]}"} \
    | awk -F'\t' -v p="$1" '$1 == p { f = 1 } END { exit !f }'
}

case "$verb" in
  ensure) ensure ;;
  add)
    ensure >/dev/null
    "$here/vcs-issue.sh" label "$pr" --add "$LABEL" ${repo[@]+"${repo[@]}"} >/dev/null
    echo ok
    ;;
  remove)
    if marked "$pr"; then
      "$here/vcs-issue.sh" label "$pr" --rm "$LABEL" ${repo[@]+"${repo[@]}"} >/dev/null
      echo ok
    else
      echo absent
    fi
    ;;
  sweep)
    # Columns of vcs-pr-list.sh: index, title, head, base, mergeable, ci, labels, milestone.
    rows="$("$here/vcs-pr-list.sh" --state all --label "$LABEL" --ci ${repo[@]+"${repo[@]}"})"
    # A closed or merged pull request does not show in the open list.
    open="$("$here/vcs-pr-list.sh" --state open --label "$LABEL" ${repo[@]+"${repo[@]}"} | awk -F'\t' '{ print $1 }')"
    while IFS=$'\t' read -r idx _ _ _ mergeable ci _; do
      [ -n "$idx" ] || continue
      reason=""
      if ! grep -qx "$idx" <<<"$open"; then
        reason=closed
      elif ! printf ',%s,' "$live" | grep -q ",$idx,"; then
        reason=no-worker
      elif [ "$ci" = success ] && [ "$mergeable" = true ]; then
        reason=healthy
      fi
      [ -n "$reason" ] || continue
      "$here/vcs-issue.sh" label "$idx" --rm "$LABEL" ${repo[@]+"${repo[@]}"} >/dev/null
      printf 'cleared\t%s\t%s\n' "$idx" "$reason"
    done <<<"$rows"
    ;;
esac
