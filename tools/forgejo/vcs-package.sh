#!/usr/bin/env bash
# List, upload, or delete a generic package of the repo's owner, and report the old versions.
#
# Answers: how does a session put a file, such as a vendor archive that a build can't fetch from
# its own source, in the package registry of the forge, in a controlled way? And which older
# versions of that package are now candidates for cleanup? See docs/Topics/Forgejo-Scripts.md.
#
# The scope is fixed on purpose:
#   - The registry type is `generic`. No other registry is reachable.
#   - The owner is the owner of the repo (origin, or --repo). The script has no owner flag.
#   - After an upload, the package is linked to that repo, so it shows on the repo's page and
#     belongs to it.
#   - A name, a version, and a file name use a short list of characters. A path, a space, or `..`
#     fails before any request leaves.
#   - The file must be a plain file, not a link, not empty, and no larger than --max-mib
#     (default 512).
#   - An upload never replaces. A version that exists stops the script. Delete it first, on
#     purpose, or pick a new version.
#
# Output, tab-separated, no header:
#   list    one row for each version: name, version, created, age in days, status. The status
#           is `newest` for the newest version of a name, `old` for any other version that is
#           at least --stale-days old (default 30), and `recent` for any other version.
#   upload  first row: `ok`, the download address, the SHA-256 of the file. Then the `list`
#           rows of the same name, so the old versions show at once. With --dry-run the first
#           row is `dry-run`, the same address, and the SHA-256, and nothing is sent.
#   delete  ok
# The script never deletes an old version by itself. It reports. `delete` removes one version
# that you name, and it refuses the newest version unless you pass --allow-newest.
#
# The upload needs `curl`, because `tea api` can't send a file. Its login is the `~/.netrc` of
# curl, and the script stops with exit 69 before any request when that file is missing. Every
# other call (the list, the link, the delete) tries `tea` first, then `curl`. A write makes one
# attempt and never falls back. FORGEJO_TOOL=tea|curl forces the tool of those calls. The script
# prints `forgejo: tool=<x>` on stderr.
#
# FORGEJO_NOW=<epoch seconds> sets the clock for the age column. A test uses it.
#
# The script runs `vcs package list`, `upload`, or `delete` of the vcs binary when the binary has
# that verb. A machine with no binary keeps the old path below. A later release drops the old
# path.
#
# Usage: forgejo-package.sh list [<name>] [--stale-days <n>] [--repo owner/name]
#        forgejo-package.sh upload <name> <version> <file> [--sha256 <hex>] [--max-mib <n>] [--stale-days <n>] [--dry-run] [--repo owner/name]
#        forgejo-package.sh delete <name> <version> [--allow-newest] [--repo owner/name]
# Exit 0  = done.
# Exit 1  = a call failed, the version exists, the checksum differs, or a delete is refused.
# Exit 64 = usage error, or a name, a version, or a file the scope rules refuse.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
# shellcheck disable=SC1091
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  case "${1:-}" in
    list | upload | delete)
      probe="$("$vcs_bin" package "$1" --probe 2>&1 </dev/null || true)"
      case "$probe" in
        *'no verb'*) ;;
        *)
          # shellcheck source=tools/forgejo/vcs-bin-lib.sh
          . "$here/vcs-bin-lib.sh"
          verb="$1"
          shift
          vcs_exec "vcs-package.sh" package "$verb" "$@"
          ;;
      esac
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  list | upload | delete) ;;
  *) usage ;;
esac

repo=""
stale_days=30
max_mib=512
want_sha=""
dry_run=0
allow_newest=0
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --stale-days) [ $# -ge 2 ] || usage; stale_days="$2"; shift 2 ;;
    --max-mib) [ "$verb" = upload ] && [ $# -ge 2 ] || usage; max_mib="$2"; shift 2 ;;
    --sha256) [ "$verb" = upload ] && [ $# -ge 2 ] || usage; want_sha="$2"; shift 2 ;;
    --dry-run) [ "$verb" = upload ] || usage; dry_run=1; shift ;;
    --allow-newest) [ "$verb" = delete ] || usage; allow_newest=1; shift ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

[[ "$stale_days" =~ ^[0-9]+$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "--stale-days takes a whole number of days"
[[ "$max_mib" =~ ^[1-9][0-9]*$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "--max-mib takes a whole number above zero"
[ -z "$want_sha" ] || [[ "$want_sha" =~ ^[0-9a-f]{64}$ ]] \
  || forgejo_die "$FORGEJO_EX_USAGE" "--sha256 takes 64 lower-case hex characters"

# The scope rules for the three names that reach the address of a request.
name_ok() { [[ "$1" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]]; }
version_ok() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$ ]] && [[ "$1" != *..* ]]; }
file_ok() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$ ]] && [[ "$1" != *..* ]]; }

case "$verb" in
  list)
    [ "${#pos[@]}" -le 1 ] || usage
    ;;
  upload)
    [ "${#pos[@]}" -eq 3 ] || usage
    ;;
  delete)
    [ "${#pos[@]}" -eq 2 ] || usage
    ;;
esac

name="${pos[0]:-}"
version="${pos[1]:-}"
if [ "$verb" != list ] || [ "${#pos[@]}" -ge 1 ]; then
  name_ok "$name" \
    || forgejo_die "$FORGEJO_EX_USAGE" "a package name holds lower-case letters, digits, '.', '_' and '-', up to 64, and starts with a letter or a digit"
fi
if [ "$verb" != list ]; then
  version_ok "$version" \
    || forgejo_die "$FORGEJO_EX_USAGE" "a version holds letters, digits, '.', '_', '+' and '-', up to 64, starts with a letter or a digit, and has no '..'"
fi

file="" file_name="" sha="" size=0
if [ "$verb" = upload ]; then
  file="${pos[2]}"
  [ -e "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "no such file: $file"
  [ ! -L "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "the file is a link. Give the file itself: $file"
  [ -f "$file" ] || forgejo_die "$FORGEJO_EX_USAGE" "not a plain file: $file"
  file_name="$(basename -- "$file")"
  file_ok "$file_name" \
    || forgejo_die "$FORGEJO_EX_USAGE" "the file name '$file_name' is not allowed. Use letters, digits, '.', '_', '+' and '-', and no '..'. Rename a copy"
  size="$(wc -c <"$file" | tr -d ' ')"
  [ "$size" -gt 0 ] || forgejo_die "$FORGEJO_EX_USAGE" "the file is empty: $file"
  [ "$size" -le $((max_mib * 1024 * 1024)) ] \
    || forgejo_die "$FORGEJO_EX_USAGE" "the file is $((size / 1024 / 1024)) MiB, over the limit of $max_mib MiB. Raise it with --max-mib on purpose"
  sha="$(sha256sum -- "$file" | cut -d' ' -f1)"
  [ -z "$want_sha" ] || [ "$want_sha" = "$sha" ] \
    || forgejo_die "$FORGEJO_EX_FAIL" "the checksum of the file is $sha, not $want_sha. Nothing was sent"
fi

forgejo_resolve_repo "$repo"
owner="${FORGEJO_REPO%%/*}"
repo_name="${FORGEJO_REPO#*/}"

# The list, the link, and the delete use `tea` or `curl`, as the other scripts do. The upload
# uses `curl` only, and it needs the login in `~/.netrc`. A dry run sends nothing, so it needs
# neither.
forgejo_pick tea curl
tool="$FORGEJO_PICKED"
export FORGEJO_TOOL="$tool"
if [ "$verb" = upload ] && [ "$dry_run" -eq 0 ]; then
  command -v curl >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_NOTOOL" "an upload needs curl, because tea can't send a file"
  [ -f "${HOME:-/nonexistent}/.netrc" ] \
    || forgejo_die "$FORGEJO_EX_NOTOOL" "an upload needs a login in ~/.netrc: a line 'machine $FORGEJO_HOST login <user> password <token>', with a token that has the write:package scope. The file is missing. Nothing was sent"
fi
now="${FORGEJO_NOW:-$(date +%s)}"

# pkg_rows [<name>]: the `list` rows of one name, or of every generic package of the owner.
# The search of the server matches part of a name, so the rows keep an exact match only.
pkg_rows() {
  local query="packages/$owner?type=generic" want="${1:-}"
  [ -z "$want" ] || query="$query&q=$want"
  forgejo_api_pages "$query"
  jq -r --arg want "$want" --argjson now "$now" --argjson stale "$stale_days" '
    def age: ((($now) - (.created_at | sub("(\\.[0-9]+)?(Z|[+-]00:00)$"; "Z") | fromdateiso8601)) / 86400 | floor);
    [.[] | select(.type == "generic") | select($want == "" or .name == $want)]
    | group_by(.name)[]
    | sort_by(.created_at) | reverse | to_entries[]
    | .key as $i | .value as $p | ($p | age) as $a
    | [ (($p.name // "") | gsub("[\t\n\r]"; " ")),
        (($p.version // "") | gsub("[\t\n\r]"; " ")),
        (($p.created_at // "") | gsub("[\t\n\r]"; " ")),
        ($a | tostring),
        (if $i == 0 then "newest" elif $a >= $stale then "old" else "recent" end) ]
    | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
}

# pkg_notice <rows>: say on stderr how many old versions the rows hold.
pkg_notice() {
  local old
  old="$(awk -F'\t' '$5 == "old" { n++ } END { print n + 0 }' <<<"$1")"
  if [ "$old" -gt 0 ]; then
    echo "forgejo-package: $old older version(s) of $name are at least $stale_days days old and may need cleanup. Remove one on purpose with: forgejo-package.sh delete $name <version>" >&2
  fi
}

url="https://$FORGEJO_HOST/api/packages/$owner/generic/$name/$version/$file_name"

case "$verb" in
  list)
    rows="$(pkg_rows "$name")"
    [ -z "$rows" ] || printf '%s\n' "$rows"
    [ -z "$name" ] || pkg_notice "$rows"
    ;;
  upload)
    rows="$(pkg_rows "$name")"
    if awk -F'\t' -v v="$version" '$2 == v { found = 1 } END { exit !found }' <<<"$rows"; then
      forgejo_die "$FORGEJO_EX_FAIL" "$name $version already exists. An upload never replaces. Pick a new version, or delete this one on purpose"
    fi
    if [ "$dry_run" -eq 1 ]; then
      printf 'dry-run\t%s\t%s\n' "$url" "$sha"
      [ -z "$rows" ] || printf '%s\n' "$rows"
      pkg_notice "$rows"
      forgejo_tool_line "$tool"
      exit 0
    fi
    # One attempt, no retry: a retry after a slow answer could race the first upload.
    curl --silent --show-error --fail-with-body --netrc -X PUT --upload-file "$file" "$url" >/dev/null \
      || forgejo_die "$FORGEJO_EX_FAIL" "the upload of $file_name to $name $version failed"
    # Link the package to the repo, so it has an owner repo and shows on the repo's page.
    if ! forgejo_api_call "$tool" "packages/$owner/generic/$name/-/link/$repo_name" POST >/dev/null 2>&1; then
      printf 'ok\t%s\t%s\n' "$url" "$sha"
      forgejo_die "$FORGEJO_EX_FAIL" "the file is uploaded, but the link to $FORGEJO_REPO failed. Link it by hand, or delete $name $version"
    fi
    printf 'ok\t%s\t%s\n' "$url" "$sha"
    rows="$(pkg_rows "$name")"
    [ -z "$rows" ] || printf '%s\n' "$rows"
    pkg_notice "$rows"
    ;;
  delete)
    rows="$(pkg_rows "$name")"
    status="$(awk -F'\t' -v v="$version" '$2 == v { print $5 }' <<<"$rows")"
    [ -n "$status" ] || forgejo_die "$FORGEJO_EX_FAIL" "$name $version is not in the registry of $owner"
    if [ "$status" = newest ] && [ "$allow_newest" -eq 0 ]; then
      forgejo_die "$FORGEJO_EX_FAIL" "$name $version is the newest version. Pass --allow-newest to delete it on purpose"
    fi
    forgejo_write "$tool" DELETE "packages/$owner/generic/$name/$version"
    echo ok
    ;;
esac

forgejo_tool_line "$tool"
