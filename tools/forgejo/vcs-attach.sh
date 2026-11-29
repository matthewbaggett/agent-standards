#!/usr/bin/env bash
# Attach files to an issue or a pull request, and optionally post one comment that shows them.
#
# Answers: how does a session put a screenshot or a log on a pull request, so that a reviewer
# sees it without the Actions page? `tea` and `fj` can't upload a file. So this script calls
# `POST /repos/{owner}/{repo}/issues/{index}/assets` with curl. See docs/Topics/Forgejo-Scripts.md.
#
# Usage: vcs-attach.sh <index> <file>... [--repo owner/name] [--comment] [--title <text>]
#
#   --repo owner/name   Default: from the `origin` remote.
#   --comment           Post one comment that embeds each image. The text is the title and the
#                       image links, so it holds no prose to lint.
#   --title <text>      First line of the comment. Default: Screenshots.
#
# Output, tab-separated, no header: one row for each file (name, download address). With
# --comment, a last line `comment posted`.
#
# A comment holds at most five attachments in the web page. The API has no such limit.
#
# Login: the token of the `tea` login in FORGEJO_TEA_LOGIN (default forgejo-mcp, the `robot`
# user), or the first line of the file in FORGEJO_TOKEN_FILE. The token goes to curl in a private
# config file. It never goes in an argument, and it never prints. FORGEJO_CURL names another
# curl, for a test with a stub.
#
# Exit: 0 ok, 1 an upload or the comment failed, 64 usage, 69 no token.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
vcs_deprecated "vcs-attach.sh" attach

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

index="${1:-}"
[ -n "$index" ] || usage
[[ "$index" =~ ^[0-9]+$ ]] || usage
shift
files=()
repo=""
comment=0
title="Screenshots"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --comment) comment=1; shift ;;
    --title) [ $# -ge 2 ] || usage; title="$2"; shift 2 ;;
    -*) usage ;;
    *) files+=("$1"); shift ;;
  esac
done
[ "${#files[@]}" -gt 0 ] || usage
for f in "${files[@]}"; do
  [ -f "$f" ] && [ ! -L "$f" ] || { echo "vcs-attach: $f is not a plain file" >&2; exit 64; }
done

if [ -z "$repo" ]; then
  url="$(git remote get-url origin)"
  repo="$(printf '%s' "$url" | sed -E 's#^(ssh://)?[^@/]+@[^:/]+[:/]([0-9]+/)?##; s#^https?://[^/]+/##; s#\.git$##')"
fi
host="git.grey.ooo"
api="https://$host/api/v1/repos/$repo"

# Find the token without printing it.
token=""
if [ -n "${FORGEJO_TOKEN_FILE:-}" ] && [ -r "$FORGEJO_TOKEN_FILE" ]; then
  token="$(head -n1 "$FORGEJO_TOKEN_FILE")"
else
  login="${FORGEJO_TEA_LOGIN:-forgejo-mcp}"
  for cfg in "$HOME/Library/Application Support/tea/config.yml" "$HOME/.config/tea/config.yml"; do
    [ -r "$cfg" ] || continue
    token="$(awk -v name="$login" '
      /^ *- name:/ { cur = $3 }
      /^ *token:/ && cur == name { print $2; exit }' "$cfg")"
    [ -z "$token" ] || break
  done
fi
[ -n "$token" ] || { echo "vcs-attach: no token. Set FORGEJO_TOKEN_FILE, or log in with tea." >&2; exit 69; }

curl_bin="${FORGEJO_CURL:-curl}"
umask 077
conf="$(mktemp)"
trap 'rm -f "$conf"' EXIT
printf 'header = "Authorization: token %s"\n' "$token" > "$conf"
unset token

lines=""
for f in "${files[@]}"; do
  name="$(basename "$f")"
  resp="$("$curl_bin" --fail-with-body -sS --config "$conf" -X POST \
    -F "attachment=@$f" "$api/issues/$index/assets?name=$name")" \
    || { echo "vcs-attach: the upload of $name failed" >&2; exit 1; }
  dl="$(printf '%s' "$resp" | sed -n 's/.*"browser_download_url":"\([^"]*\)".*/\1/p')"
  [ -n "$dl" ] || { echo "vcs-attach: no download address for $name" >&2; exit 1; }
  printf '%s\t%s\n' "$name" "$dl"
  lines="$lines\n![$name]($dl)"
done

if [ "$comment" -eq 1 ]; then
  # Escape the title for JSON: backslash, then double quote.
  esc="$(printf '%s' "$title" | sed 's/\\/\\\\/g; s/"/\\"/g')"
  printf '{"body":"%s\\n%s"}' "$esc" "$lines" \
    | "$curl_bin" --fail-with-body -sS --config "$conf" -X POST \
      -H 'Content-Type: application/json' --data @- "$api/issues/$index/comments" >/dev/null \
    || { echo "vcs-attach: the comment failed" >&2; exit 1; }
  echo "comment posted"
fi
