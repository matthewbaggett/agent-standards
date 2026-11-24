#!/usr/bin/env bash
# Print the commit statuses of one commit, one line for each status.
#
# Answers: what did each CI check say about this commit? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header: context, state, target-url.
#   state       success, pending, failure, error, or warning, as Forgejo reports it.
#   target-url  a full web address. Forgejo gives a path, and this script adds the host.
#   description  with --description only: a fourth and last column. Tabs and newlines in the
#                text become spaces, so a row stays one line. Empty when the check has none.
# The API returns every status ever posted, newest first. With --latest, the script keeps the
# newest row for each context, sorted by context.
#
# Tools: `fj` can't read statuses by sha, so the order is `tea api`, then `curl --netrc`.
# FORGEJO_TOOL=tea|curl forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# The script runs `vcs pr statuses` of the vcs binary when the binary has that verb. A binary from
# before v0.0.7 lacks it, and so does a host with no binary. In both cases the script keeps the
# old path below. A later release drops the old path.
#
# Usage: forgejo-statuses.sh <sha> [--latest] [--description] [--repo owner/name]
# Exit 0  = printed the rows (an empty list is not an error).
# Exit 1  = the call failed, or the commit is not found.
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
  probe="$("$vcs_bin" pr statuses 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-statuses.sh" pr statuses "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

sha=""
latest=0
desc=0
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --latest) latest=1; shift ;;
    --description) desc=1; shift ;;
    --repo) repo="${2:?}"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$sha" ] || usage; sha="$1"; shift ;;
  esac
done
[[ "$sha" =~ ^[0-9A-Za-z._/-]+$ ]] || usage

forgejo_resolve_repo "$repo"

# Read every page. Forgejo caps a page at 50 rows. An empty page ends the loop.
pages="[]"
page=1
while [ "$page" -le 20 ]; do
  forgejo_api "repos/$FORGEJO_REPO/commits/$sha/statuses?limit=50&page=$page"
  jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $sha"
  [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
  pages="$(jq -s '.[0] + .[1]' <(printf '%s' "$pages") <(printf '%s' "$FORGEJO_BODY"))"
  page=$((page + 1))
done

base="$(forgejo_url_base)"
jq -r --arg base "$base" --argjson latest "$latest" --argjson desc "$desc" '
  def field: (. // "") | tostring | gsub("[\t\n\r]"; " ");
  (sort_by(.id) | reverse) as $rows
  | (if $latest == 1 then ($rows | unique_by(.context)) else $rows end)
  | .[]
  | (.target_url // "") as $u
  | [ (.context | field), (.status | field),
      (if ($u | startswith("/")) then $base + $u else $u end | field) ]
      + (if $desc == 1 then [ (.description | field) ] else [] end)
  | join("\t")
' <<<"$pages" | forgejo_clean

forgejo_tool_line
