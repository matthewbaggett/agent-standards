#!/usr/bin/env bash
# Find each repo on the Forgejo host that consumes agent-standards, and write the registry.
#
# Answers: which projects import agent-standards as a submodule? See docs/Topics/Consumers.md.
#
# A repo is a consumer when its default branch holds a `.gitmodules` file with an
# `agent-standards` entry. The script reads every repo that the token can see, so run it with a
# token that sees the private repos. It keeps `first_seen` of a repo that the registry already holds.
# It never removes a row. It marks a repo that no longer matches as `gone`, so a person decides.
#
# Registry: docs/consumers/registry.tsv, tab-separated, with a header row.
#   repo        owner/name
#   branch      the default branch
#   archived    true or false
#   path        the submodule path, from .gitmodules
#   first_seen  the date the scan first saw the repo
#   status      active, or gone when the last scan found no submodule
#
# Tool: `tea api` with the login named by TEA_LOGIN (default: the default login). The fallback is
# `curl --netrc`. The script prints `consumers: tool=<x>` on stderr.
#
# Usage: consumers-scan.sh [--registry <file>] [--dry-run]
# Exit 0  = wrote the registry (or printed it, with --dry-run).
# Exit 1  = a call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

HOST=${FORGEJO_HOST:-https://git.grey.ooo}
SELF_REPO=${AGENT_STANDARDS_REPO:-Grey.ooo/agent-standards}
REGISTRY="$(dirname "${BASH_SOURCE[0]}")/../../docs/consumers/registry.tsv"
DRY=0

while [ $# -gt 0 ]; do
  case $1 in
    --registry) REGISTRY=${2:?--registry needs a file}; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "consumers-scan: unknown argument: $1" >&2; exit 64 ;;
  esac
done

command -v jq >/dev/null 2>&1 || { echo "consumers-scan: jq is not installed" >&2; exit 69; }

TOOL=""
if command -v tea >/dev/null 2>&1 && tea api ${TEA_LOGIN:+-l "$TEA_LOGIN"} /user >/dev/null 2>&1; then
  TOOL=tea
elif command -v curl >/dev/null 2>&1; then
  TOOL=curl
else
  echo "consumers-scan: neither tea nor curl is usable" >&2
  exit 69
fi
echo "consumers: tool=$TOOL" >&2

# api <path>: print the response body. A non-2xx answer is a failed call. `tea api` exits 0 on a
# 404, so the status line of `-i` decides.
api() {
  if [ "$TOOL" = tea ]; then
    local out code
    out=$(tea api -i ${TEA_LOGIN:+-l "$TEA_LOGIN"} "$1" 2>&1) || return 1
    code=$(head -n 1 <<<"$out" | awk '{print $2}')
    case $code in 2??) ;; *) return 1 ;; esac
    awk 'body { print } /^\r?$/ { body = 1 }' <<<"$out"
  else
    curl -fsS --netrc "$HOST/api/v1$1" 2>/dev/null
  fi
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Read every repo, page by page. An empty page ends the loop.
: >"$TMP/repos.tsv"
page=1
while :; do
  body=$(api "/repos/search?limit=50&page=$page") || { echo "consumers-scan: repo search failed" >&2; exit 1; }
  [ "$(jq '.data | length' <<<"$body")" -eq 0 ] && break
  jq -r '.data[] | [.full_name, .default_branch, .archived] | @tsv' <<<"$body" >>"$TMP/repos.tsv"
  page=$((page + 1))
done

# Keep the old first_seen date for a repo the registry already holds.
today=$(date -u +%Y-%m-%d)
: >"$TMP/old.tsv"
[ -f "$REGISTRY" ] && tail -n +2 "$REGISTRY" >"$TMP/old.tsv"

: >"$TMP/new.tsv"
while IFS=$'\t' read -r repo branch archived; do
  [ "$repo" = "$SELF_REPO" ] && continue
  mods=$(api "/repos/$repo/raw/.gitmodules?ref=$branch") || continue
  # Read the path of the submodule whose url names agent-standards.
  path=$(awk '
    /^\[submodule/ { p = ""; u = "" }
    /^[[:space:]]*path[[:space:]]*=/ { sub(/^[^=]*=[[:space:]]*/, ""); p = $0 }
    /^[[:space:]]*url[[:space:]]*=/ { sub(/^[^=]*=[[:space:]]*/, ""); u = $0 }
    u ~ /agent-standards/ && p != "" { print p; exit }
  ' <<<"$mods")
  [ -n "$path" ] || continue
  seen=$(awk -F'\t' -v r="$repo" '$1 == r { print $5 }' "$TMP/old.tsv")
  printf '%s\t%s\t%s\t%s\t%s\tactive\n' "$repo" "$branch" "$archived" "$path" "${seen:-$today}" >>"$TMP/new.tsv"
done <"$TMP/repos.tsv"

# A repo in the old registry with no new match stays, marked gone.
while IFS=$'\t' read -r repo branch archived path seen _; do
  grep -q "^$repo	" "$TMP/new.tsv" || printf '%s\t%s\t%s\t%s\t%s\tgone\n' "$repo" "$branch" "$archived" "$path" "$seen" >>"$TMP/new.tsv"
done <"$TMP/old.tsv"

{
  printf 'repo\tbranch\tarchived\tpath\tfirst_seen\tstatus\n'
  LC_ALL=C sort -t "$(printf '\t')" -k1,1 "$TMP/new.tsv"
} >"$TMP/registry.tsv"

if [ "$DRY" -eq 1 ]; then
  cat "$TMP/registry.tsv"
else
  mkdir -p "$(dirname "$REGISTRY")"
  cp "$TMP/registry.tsv" "$REGISTRY"
  echo "consumers-scan: wrote $(($(wc -l <"$REGISTRY") - 1)) rows to $REGISTRY" >&2
fi
