#!/usr/bin/env bash
# Upload one image, GIF, or video as an attachment of an issue or a pull request.
#
# Answers: how does a screenshot get onto a pull request or an issue? See
# docs/Topics/Forgejo-Scripts.md. A screenshot attaches to the tracker. It is never committed.
#
# Output: one row, tab-separated, no header: name, browser_download_url, markdown link.
#   markdown  `![name](url)` for an image or a GIF. `[name](url)` for a video.
# The text of the link is the file name. Paste the third column in a comment or a description.
#
# The call is POST /repos/{owner}/{repo}/issues/{index}/assets, with one multipart field named
# `attachment`. A pull request has an issue index too, so --pr and --issue use the same call.
#
# Checks before any request: the file is a plain file (not a link, not empty), its name uses
# letters, digits, and . _ + - and space only, its extension is an image, a GIF, or a video, and its
# size is at most --max-bytes (default 5242880, 5 MiB). Anything else exits 64 and sends nothing.
#
# Tools: `tea api` and `fj` can't send a file, so the upload uses `curl --netrc` only. The login is
# the `~/.netrc` of curl, with a token that has the write:issue scope. The token never goes on a
# command line. When curl or `~/.netrc` is missing, the script exits 69 before any request. FORGEJO_TOOL
# may be `curl` or unset. The script prints `forgejo: tool=curl` on stderr. A write makes one
# attempt and never falls back, so a slow answer can't attach the file twice.
#
# Usage: forgejo-attach.sh <file> --pr N | --issue N [--repo owner/name] [--max-bytes N]
# Exit 0  = attached. Exit 1 = the call failed. Exit 64 = usage error, or a file that is refused.
# Exit 69 = no usable tool or no login.

# FORGEJO_USED is read by forgejo_tool_line.
# shellcheck disable=SC2034
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

file="" index="" repo="" max_bytes=5242880
while [ $# -gt 0 ]; do
  case "$1" in
    --pr | --issue)
      [ -z "$index" ] && [ $# -ge 2 ] || usage
      index="$2"
      shift 2
      ;;
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --max-bytes) [ $# -ge 2 ] || usage; max_bytes="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$file" ] || usage; file="$1"; shift ;;
  esac
done
[ -n "$file" ] && [ -n "$index" ] || usage
[[ "$index" =~ ^[1-9][0-9]*$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "the issue or pull request number must be a whole number, got: $index"
[[ "$max_bytes" =~ ^[1-9][0-9]*$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "--max-bytes must be a whole number of bytes, got: $max_bytes"

[ -e "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "no such file: $file"
[ ! -L "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "the file is a link. Give the file itself: $file"
[ -f "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "not a plain file: $file"
name="$(basename -- "$file")"
[[ "$name" =~ ^[A-Za-z0-9._+\ -]+$ ]] \
  || forgejo_die "$FORGEJO_EX_USAGE" "the file name '$name' is not allowed. Use letters, digits, space, '.', '_', '+' and '-'. Rename a copy"

ext="${name##*.}"
ext="$(tr '[:upper:]' '[:lower:]' <<<"$ext")"
[ "$ext" != "$(tr '[:upper:]' '[:lower:]' <<<"$name")" ] || ext=""
kind="" mime=""
case "$ext" in
  png) kind=image mime=image/png ;;
  jpg | jpeg) kind=image mime=image/jpeg ;;
  gif) kind=image mime=image/gif ;;
  webp) kind=image mime=image/webp ;;
  avif) kind=image mime=image/avif ;;
  bmp) kind=image mime=image/bmp ;;
  mp4 | m4v) kind=video mime=video/mp4 ;;
  webm) kind=video mime=video/webm ;;
  mov) kind=video mime=video/quicktime ;;
  ogv) kind=video mime=video/ogg ;;
  *) forgejo_die "$FORGEJO_EX_USAGE" "'$name' is not an image, a GIF, or a video. This script attaches screenshots and recordings only. Allowed extensions: png jpg jpeg gif webp avif bmp mp4 m4v webm mov ogv" ;;
esac

size="$(stat -c %s -- "$file")"
[ "$size" -gt 0 ] || forgejo_die "$FORGEJO_EX_USAGE" "the file is empty: $file"
[ "$size" -le "$max_bytes" ] \
  || forgejo_die "$FORGEJO_EX_USAGE" "the file is $size bytes, over the limit of $max_bytes bytes. Make it smaller, or raise --max-bytes on purpose"

forgejo_resolve_repo "$repo"

case "${FORGEJO_TOOL:-curl}" in
  curl) ;;
  fj | tea) forgejo_die "$FORGEJO_EX_NOTOOL" "${FORGEJO_TOOL} cannot send a file. Use curl" ;;
  *) forgejo_die "$FORGEJO_EX_USAGE" "FORGEJO_TOOL must be fj, tea, or curl. Got: $FORGEJO_TOOL" ;;
esac
command -v curl >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_NOTOOL" "an attachment needs curl, because fj and tea can't send a file"
[ -f "${HOME:-/nonexistent}/.netrc" ] \
  || forgejo_die "$FORGEJO_EX_NOTOOL" "an attachment needs a login in ~/.netrc: a line 'machine $FORGEJO_HOST login <user> password <token>', with a token that has the write:issue scope. The file is missing. Nothing was sent"

# The name is checked above, so it holds no ; , or quote that would break the form field. The
# call runs from the folder of the file, so the field holds a bare name.
url="https://$FORGEJO_HOST/api/v1/repos/$FORGEJO_REPO/issues/$index/assets"
body="$(cd "$(dirname -- "$file")" && curl --silent --show-error --fail-with-body --netrc -X POST \
  -F "attachment=@$name;type=$mime" "$url")" \
  || { FORGEJO_USED=curl; forgejo_die "$FORGEJO_EX_FAIL" "the upload of $name to $FORGEJO_REPO#$index failed"; }
FORGEJO_USED=curl

link="$(jq -r '.browser_download_url // empty' <<<"$body" 2>/dev/null || true)"
[ -n "$link" ] || forgejo_die "$FORGEJO_EX_FAIL" "the server took the upload of $name, but sent no download address"
got_name="$(jq -r '.name // empty' <<<"$body")"
got_name="${got_name:-$name}"

jq -rn --arg n "$got_name" --arg u "$link" --arg k "$kind" '
  def field: gsub("[\t\n\r]"; " ");
  ($n | field) as $n | ($u | field) as $u
  | [ $n, $u, (if $k == "image" then "![\($n)](\($u))" else "[\($n)](\($u))" end) ]
  | join("\t")
' | forgejo_clean

forgejo_tool_line
