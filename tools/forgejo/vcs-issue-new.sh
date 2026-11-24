#!/usr/bin/env bash
# List the issues newer than one index, or print the highest index, one line for each.
#
# Answers: the issues newer than one index, and the highest issue or pull request index.
# See docs/Topics/Forgejo-Scripts.md. The triage loop keeps a high-water mark and asks this
# question each round. Issues and pull requests share one index space, so a mark moves on a PR.
#
# Output, tab-separated, no header, newest first: index, kind, author, title.
#   kind    issue or pr.
#   author  the login of the person or bot that opened it.
# Only an issue is listed by default. With --kind any, a pull request is listed too. The script
# reads newest first and stops at the first page that holds an index at or below <index>, so it
# never stops short on a fixed limit. Titles lose any tab or newline.
# With --top, it prints one number: the highest index of any issue or pull request, in any
# state. It takes no <index>.
#
# Tools: `fj` has no raw API, so the order is `tea api`, then `curl --netrc`.
# FORGEJO_TOOL=tea|curl forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# The script runs `vcs issue newer` or `vcs issue top` of the vcs binary when the binary has the
# verb. A binary from before v0.0.8 lacks it, and so does a machine with no binary. In both cases
# the script keeps its old path below. A later release drops the old path.
#
# Usage: forgejo-issue-new.sh <index> [--state open|all] [--kind issue|any] [--repo owner/name]
#        forgejo-issue-new.sh --top [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
# shellcheck disable=SC1091
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. A probe with no argument reaches no server. `--top` becomes
# `vcs issue top`. Every other call becomes `vcs issue newer`.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" issue newer 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      verb=newer
      args=()
      for a in "$@"; do
        if [ "$a" = "--top" ]; then verb=top; else args+=("$a"); fi
      done
      vcs_exec "vcs-issue-new.sh" issue "$verb" "${args[@]+"${args[@]}"}"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        forgejo/       forgejo/p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

mark=""
state="open"
kind="issue"
top=0
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --state) [ $# -ge 2 ] || usage; state="$2"; shift 2 ;;
    --kind) [ $# -ge 2 ] || usage; kind="$2"; shift 2 ;;
    --top) top=1; shift ;;
    -*) usage ;;
    *) [ -z "$mark" ] || usage; mark="$1"; shift ;;
  esac
done
case "$state" in open | all) ;; *) usage ;; esac
case "$kind" in issue | any) ;; *) usage ;; esac
if [ "$top" -eq 1 ]; then
  [ -z "$mark" ] || usage
else
  [[ "$mark" =~ ^[0-9]+$ ]] || usage
fi

forgejo_resolve_repo "$repo"

base="repos/$FORGEJO_REPO/issues?sort=created&direction=desc"

if [ "$top" -eq 1 ]; then
  forgejo_api "$base&state=all&limit=1"
  jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list of issues"
  jq -r '.[0].number // 0 | tostring' <<<"$FORGEJO_BODY"
  forgejo_tool_line
  exit 0
fi

base+="&state=$state"
[ "$kind" = any ] || base+="&type=issues"

rows="[]"
page=1
while [ "$page" -le 40 ]; do
  forgejo_api "$base&limit=50&page=$page"
  jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list of issues"
  [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
  rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
  # A page that holds an index at or below the mark means every newer row has been read.
  [ "$(jq --argjson m "$mark" '[.[] | select(.number <= $m)] | length' <<<"$FORGEJO_BODY")" -eq 0 ] || break
  page=$((page + 1))
done

jq -r --argjson m "$mark" '
  map(select(.number > $m)) | sort_by(.number) | reverse | .[]
  | [ (.number | tostring),
      (if .pull_request then "pr" else "issue" end),
      (.user.login // ""),
      (.title // "") ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$rows" | forgejo_clean

forgejo_tool_line
