#!/usr/bin/env bash
# Print the timeline of one issue, one line for each event, oldest first.
#
# Answers: what happened on this index, and when? It decides whether a claim is stale: when did
# the `⏳in-progress` label go on, and did a comment, a commit, or a push come after it? See
# docs/Topics/Forgejo-Scripts.md and docs/Topics/VCS.md. It works for a pull request too.
#
# Output, tab-separated, no header: event-id, created, type, user, detail.
#   created  a UTC time stamp, such as 2026-10-04T13:22:57Z.
#   type     the type that Forgejo gives: comment, label, change_title, pull_push, commit_ref, and
#            others.
#   detail   by type:
#              label         `+name` when the label went on, `-name` when it came off
#              change_title  `old title -> new title`
#              pull_push     `push <sha>,<sha>`, or `force-push <sha>` after a force push
#              commit_ref    the commit sha, when the event has one, else the text
#              any other     the text of the event on one line. Each newline becomes the two
#                            characters \n. Empty when the event has no text.
#
# Tools: `fj` has no timeline, so the order is `tea api`, then `curl --netrc`. FORGEJO_TOOL=tea|curl
# forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# The script runs `vcs issue timeline` of the vcs binary when the binary has that verb. A binary
# from before v0.0.7 lacks it, and so does a machine with no binary. In both cases the script
# keeps its old path below. A later release drops the old path.
#
# Usage: forgejo-issue-timeline.sh <n> [--repo owner/name]
# Exit 0  = printed the rows (an empty timeline is not an error).
# Exit 1  = the call failed, or the issue is not found.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. A probe with no argument reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" issue timeline 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-issue-timeline.sh" issue timeline "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

n=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$n" ] || usage; n="$1"; shift ;;
  esac
done
[[ "$n" =~ ^[0-9]+$ ]] || usage

forgejo_resolve_repo "$repo"

forgejo_api_pages "repos/$FORGEJO_REPO/issues/$n/timeline"

jq -r '
  def one: (. // "") | tostring | gsub("\r"; "") | gsub("\n"; "\\n") | gsub("\t"; " ");
  sort_by(.created_at, .id)
  | .[]
  | [ (.id | tostring),
      (.created_at // ""),
      (.type // ""),
      (.user.login // ""),
      ( if .type == "label" then
          (if (.body // "") == "" then "-" else "+" end) + (.label.name // "")
        elif .type == "change_title" then
          ((.old_title // "") + " -> " + (.new_title // ""))
        elif .type == "pull_push" and ((.body // "") | try fromjson catch null | type) == "object" then
          # The body is JSON: {"is_force_push":false,"commit_ids":["<sha>",...]}
          (.body | fromjson) as $p
          | (if $p.is_force_push == true then "force-push " else "push " end) + (($p.commit_ids // []) | join(","))
        elif .type == "commit_ref" and (.ref_commit_sha // "") != "" then
          .ref_commit_sha
        else (.body // "") end
      ) ]
  | map(one)
  | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean

forgejo_tool_line
