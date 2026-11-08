#!/usr/bin/env bash
# List, edit, or delete the comments of an issue or a pull request.
#
# Answers: how do I read a comment id, fix a comment, or release a claim comment without naming
# a tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each comment: comment-id, user, created, body, updated. The body is on
#           one line. A newline in it is the two characters \n. A tab in it is a space. The
#           updated time is last, so the body stays in column 4. It is the edit time. A
#           comment never edited shows its created time.
#   edit    ok
#   delete  ok
#
# Text always comes from a file, never from the command line. The script lints the body before
# any tool runs. A finding, or a linter that can't run, sends nothing (exit 65 or 69).
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj` is not tried. It prints no comment id, and it has no command to
# edit or delete a comment by id. FORGEJO_TOOL=tea|curl forces one tool. The script prints
# `forgejo: tool=<x>` on stderr. A write makes one attempt. It never falls back to another tool.
#
# A body that `edit` sends gets a hidden trace line at the end (forgejo_trace_stamp in
# forgejo-lib.sh). `--trace <skill>[:<step>]` fills the skill and the step. `$FORGEJO_TRACE` is
# the fallback. An exact claim line gets no trace line.
#
# Usage: forgejo-comment.sh list <n> [--repo owner/name]
#        forgejo-comment.sh edit <comment-id> --body-file <file> [--repo owner/name]
#        forgejo-comment.sh delete <comment-id> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the comment is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = no usable tool, or the linter can't run.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  list | edit | delete) ;;
  *) usage ;;
esac

id=""
body_file=""
repo=""
trace="${FORGEJO_TRACE:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --trace) [ "$verb" = edit ] && [ $# -ge 2 ] || usage; trace="$2"; shift 2 ;;
    --body-file) [ "$verb" = edit ] && [ $# -ge 2 ] || usage; body_file="$2"; shift 2 ;;
    -*) usage ;;
    *)
      [ -z "$id" ] || usage
      id="$1"
      shift
      ;;
  esac
done

[[ "$id" =~ ^[0-9]+$ ]] || usage
[ "$verb" != edit ] || [ -n "$body_file" ] || usage

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Lint what we send, before any tool runs. Read the body once, lint that copy, and send that same
# copy. No flag or variable turns the lint off.
if [ -n "$body_file" ]; then
  forgejo_stage_body "$body_file" "$tmp/body.txt"
  body_file="$tmp/body.txt"
  forgejo_lint_comment "$body_file"
  forgejo_trace_stamp "$body_file" "$trace"
fi

forgejo_resolve_repo "$repo"

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

case "$verb" in
  list)
    # This endpoint ignores `limit` and `page`. It returns every comment in one answer. A paging
    # loop would read the same list again on each page.
    FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/issues/$id/comments"
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list of comments"
    jq -r '.[] | [
        (.id | tostring),
        (.user.login // ""),
        (.created_at // ""),
        ((.body // "") | gsub("\r"; "") | gsub("\n"; "\\n") | gsub("\t"; " ")),
        (.updated_at // .created_at // "")
      ] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
  edit)
    jq -n --rawfile b "$body_file" '{body: $b}' >"$tmp/req.json"
    forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/issues/comments/$id" "$tmp/req.json"
    jq -e 'type == "object" and has("id")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the comment"
    echo ok
    ;;
  delete)
    forgejo_write "$tool" DELETE "repos/$FORGEJO_REPO/issues/comments/$id"
    echo ok
    ;;
esac

forgejo_tool_line "$tool"
