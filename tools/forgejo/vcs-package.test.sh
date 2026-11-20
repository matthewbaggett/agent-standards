#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-package.sh. Stubs `curl` on PATH. See forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-package.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-package.sh

log() { cat "$FT_WORK/calls.log"; }

# The shared curl stub reads `/api/v1/` paths only. A package upload goes to `/api/packages/`, so
# this test makes its own stub. A read, a link, and a delete use the fixtures of `/api/v1/`. An
# upload writes one `UPLOAD` line, and it never sends the file anywhere.
#   STUB_UPLOAD_FAIL=1  the upload fails, as `curl --fail-with-body` does on a 409
#   STUB_LINK_FAIL=1    the link call fails
ft_make_package_curl() {
  cat >"$FT_WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >>"$FT_WORK/calls.log"
method=GET upload="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --upload-file) upload="$2"; shift 2 ;;
    --data | -H) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
case "$url" in
  */api/packages/*)
    [ "${STUB_UPLOAD_FAIL:-}" != 1 ] || exit 22
    echo "UPLOAD $method ${url#https://*/} $(basename "$upload") $(wc -c <"$upload" | tr -d ' ')" >>"$FT_WORK/calls.log"
    exit 0 ;;
esac
path="$(printf '%s' "$url" | sed -E 's#^https://[^/]+/api/v1/##')"
echo "REQ $method $path" >>"$FT_WORK/calls.log"
case "$path" in */-/link/*) [ "${STUB_LINK_FAIL:-}" != 1 ] || exit 22 ;; esac
key="$(printf '%s' "$path" | sed -E 's#[^A-Za-z0-9]+#_#g')"
[ "$method" = GET ] || key="${method}_$key"
[ -f "$FT_WORK/fix/$key.json" ] || { echo "stub curl: no fixture $key" >&2; exit 22; }
cat "$FT_WORK/fix/$key.json"
STUB
  chmod +x "$FT_WORK/bin/curl"
}

ft_tools curl
ft_make_package_curl

# An upload needs the login in `~/.netrc`. This HOME has one. A case below removes it.
export HOME="$FT_WORK/home"
mkdir -p "$HOME"
printf 'machine git.grey.ooo login u password t\n' >"$HOME/.netrc"

export FORGEJO_NOW
# Fixed epoch of 2026-11-12T12:00:00Z. GNU `date -d` and BSD `date` disagree, so use no date tool.
FORGEJO_NOW=1794484800

# The registry of owner `o`. `bedrock` has three versions: 0 days, 11 days, and 103 days old.
# `bedrock-extra` is another package whose name holds `bedrock`, and a `container` package has
# the same name. The server's search matches part of a name, and it returns both kinds.
ft_fixture 'packages_o_type_generic_q_bedrock_limit_50_page_1' '[
  {"type":"generic","name":"bedrock","version":"1.21.0","created_at":"2026-11-01T12:00:00Z"},
  {"type":"generic","name":"bedrock","version":"1.26.63.1","created_at":"2026-11-12T10:00:00Z"},
  {"type":"generic","name":"bedrock","version":"1.20.0","created_at":"2026-08-01T12:00:00Z"},
  {"type":"generic","name":"bedrock-extra","version":"9","created_at":"2026-11-12T11:00:00Z"},
  {"type":"container","name":"bedrock","version":"latest","created_at":"2026-11-12T11:30:00Z"}]'
ft_fixture 'packages_o_type_generic_q_bedrock_limit_50_page_2' '[]'
ft_fixture 'packages_o_type_generic_limit_50_page_1' '[
  {"type":"generic","name":"bedrock","version":"1.26.63.1","created_at":"2026-11-12T10:00:00Z"},
  {"type":"generic","name":"zip-tool","version":"2","created_at":"2026-11-11T12:00:00.123Z"},
  {"type":"generic","name":"zip-tool","version":"1","created_at":"2026-01-01T12:00:00+00:00"}]'
ft_fixture 'packages_o_type_generic_limit_50_page_2' '[]'
ft_fixture 'packages_x_type_generic_q_bedrock_limit_50_page_1' '[]'
ft_fixture 'packages_x_type_generic_q_bedrock_limit_50_page_2' '[]'
ft_fixture 'POST_packages_o_generic_bedrock_link_r' ''
ft_fixture 'POST_packages_x_generic_bedrock_link_y' ''
ft_fixture 'DELETE_packages_o_generic_bedrock_1_20_0' ''
ft_fixture 'DELETE_packages_o_generic_bedrock_1_26_63_1' ''

printf 'zip bytes' >"$FT_WORK/b.zip"
SHA="$(sha256sum "$FT_WORK/b.zip" | cut -d' ' -f1)"
: >"$FT_WORK/empty.zip"
head -c 2097152 /dev/zero >"$FT_WORK/big.zip"
ln -s "$FT_WORK/b.zip" "$FT_WORK/link.zip"
cp "$FT_WORK/b.zip" "$FT_WORK/bad name.zip"
cp "$FT_WORK/b.zip" "$FT_WORK/a..b.zip"
mkdir "$FT_WORK/adir"

# === list =====================================================================
ft_run "list one name" "$S" list bedrock
ft_eq "exit" "$FT_RC" 0
ft_eq "rows, newest first, exact name only" "$FT_OUT" "$(printf 'bedrock\t1.26.63.1\t2026-11-12T10:00:00Z\t0\tnewest\nbedrock\t1.21.0\t2026-11-01T12:00:00Z\t11\trecent\nbedrock\t1.20.0\t2026-08-01T12:00:00Z\t103\told')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "the old version is reported" "$FT_ERR" "1 older version(s) of "
ft_clean_output "list"
ft_run "list with a longer stale window" "$S" list bedrock --stale-days 200
ft_has "the 103-day version is recent" "$FT_OUT" "$(printf '103\trecent')"
ft_run "list every package" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_eq "rows grouped by name" "$FT_OUT" "$(printf 'bedrock\t1.26.63.1\t2026-11-12T10:00:00Z\t0\tnewest\nzip-tool\t2\t2026-11-11T12:00:00.123Z\t1\tnewest\nzip-tool\t1\t2026-01-01T12:00:00+00:00\t315\told')"
ft_run "list with --repo" "$S" list bedrock --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_has "asks the owner of --repo" "$(log)" "packages/x?type=generic"
ft_run "list with a bad name" "$S" list 'Bad Name'
ft_eq "exit 64" "$FT_RC" 64
ft_eq "no request left" "$(ft_calls curl)" 0

# === upload ===================================================================
ft_run "upload" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip"
ft_eq "exit" "$FT_RC" 0
ft_eq "first row" "$(head -n 1 <<<"$FT_OUT")" "$(printf 'ok\thttps://git.grey.ooo/api/packages/o/generic/bedrock/1.27.0.0/b.zip\t%s' "$SHA")"
ft_has "the old versions show at once" "$FT_OUT" "$(printf 'bedrock\t1.20.0\t2026-08-01T12:00:00Z\t103\told')"
ft_has "one upload, to the scoped address" "$(log)" "UPLOAD PUT api/packages/o/generic/bedrock/1.27.0.0/b.zip b.zip 9"
ft_eq "one upload" "$(grep -c '^UPLOAD' "$FT_WORK/calls.log")" 1
ft_has "the package is linked to the repo" "$(log)" "REQ POST packages/o/generic/bedrock/-/link/r"
ft_has "the cleanup notice" "$FT_ERR" "1 older version(s) of bedrock are at least 30 days old"
ft_has "the notice names the delete call" "$FT_ERR" "forgejo-package.sh delete bedrock <version>"
ft_has "netrc" "$(log)" "--netrc"
ft_has "no retry on a slow answer" "$(log)" "--fail-with-body"
ft_clean_output "upload"

ft_run "upload with a matching checksum" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --sha256 "$SHA"
ft_eq "exit" "$FT_RC" 0
ft_run "upload with a different checksum" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --sha256 "$(printf '0%.0s' {1..64})"
ft_eq "exit 1" "$FT_RC" 1
ft_has "names both sums" "$FT_ERR" "$SHA"
ft_eq "no request left" "$(ft_calls curl)" 0
ft_run "upload with a malformed checksum" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --sha256 nothex
ft_eq "exit 64" "$FT_RC" 64

ft_run "upload of a version that exists" "$S" upload bedrock 1.21.0 "$FT_WORK/b.zip"
ft_eq "exit 1" "$FT_RC" 1
ft_has "says it never replaces" "$FT_ERR" "never replaces"
ft_eq "nothing uploaded" "$(grep -c '^UPLOAD' "$FT_WORK/calls.log")" 0

ft_run "dry run" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --dry-run
ft_eq "exit" "$FT_RC" 0
ft_eq "first row" "$(head -n 1 <<<"$FT_OUT")" "$(printf 'dry-run\thttps://git.grey.ooo/api/packages/o/generic/bedrock/1.27.0.0/b.zip\t%s' "$SHA")"
ft_eq "nothing uploaded" "$(grep -c '^UPLOAD' "$FT_WORK/calls.log")" 0
ft_lacks "nothing linked" "$(log)" "link"
ft_has "the cleanup notice" "$FT_ERR" "1 older version(s)"

rm "$HOME/.netrc"
ft_run "upload with no login" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip"
ft_eq "exit 69" "$FT_RC" 69
# shellcheck disable=SC2088
ft_has "says what to add" "$FT_ERR" "~/.netrc"
ft_has "says the scope" "$FT_ERR" "write:package"
ft_eq "no request left" "$(ft_calls curl)" 0
ft_run "a dry run needs no login" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --dry-run
ft_eq "exit" "$FT_RC" 0
ft_run "a list needs no netrc file here" "$S" list bedrock
ft_eq "exit" "$FT_RC" 0
printf 'machine git.grey.ooo login u password t\n' >"$HOME/.netrc"

ft_run "upload to another repo" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip" --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_has "the owner is the owner of --repo" "$(log)" "UPLOAD PUT api/packages/x/generic/bedrock/1.27.0.0/b.zip"
ft_has "linked to that repo" "$(log)" "link/y"
ft_lacks "no old version, no notice" "$FT_ERR" "older version"

STUB_UPLOAD_FAIL=1 ft_run "upload fails" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip"
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok row" "$FT_OUT" "ok"
ft_lacks "no link after a failed upload" "$(log)" "link"
STUB_LINK_FAIL=1 ft_run "link fails" "$S" upload bedrock 1.27.0.0 "$FT_WORK/b.zip"
ft_eq "exit 1" "$FT_RC" 1
ft_has "the ok row still shows, so the address is not lost" "$FT_OUT" "ok"
ft_has "says the link failed" "$FT_ERR" "link to o/r failed"

# The scope rules fail before any request leaves.
for bad in 'Bad' '../x' 'a/b' '-lead' ''; do
  ft_run "upload, bad name '$bad'" "$S" upload "$bad" 1.0 "$FT_WORK/b.zip"
  ft_eq "exit 64" "$FT_RC" 64
done
for bad in '../1' '1..2' 'a/b' '-1' 'v 1'; do
  ft_run "upload, bad version '$bad'" "$S" upload bedrock "$bad" "$FT_WORK/b.zip"
  ft_eq "exit 64" "$FT_RC" 64
done
ft_run "upload, a file name with a space" "$S" upload bedrock 1.0 "$FT_WORK/bad name.zip"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, a file name with .." "$S" upload bedrock 1.0 "$FT_WORK/a..b.zip"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, a link" "$S" upload bedrock 1.0 "$FT_WORK/link.zip"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, a folder" "$S" upload bedrock 1.0 "$FT_WORK/adir"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, no such file" "$S" upload bedrock 1.0 "$FT_WORK/none.zip"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, an empty file" "$S" upload bedrock 1.0 "$FT_WORK/empty.zip"
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, over the size limit" "$S" upload bedrock 1.0 "$FT_WORK/big.zip" --max-mib 1
ft_eq "exit 64" "$FT_RC" 64
ft_has "names the limit" "$FT_ERR" "limit of 1 MiB"
ft_run "upload, a bad --max-mib" "$S" upload bedrock 1.0 "$FT_WORK/b.zip" --max-mib 0
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload, a bad --stale-days" "$S" upload bedrock 1.0 "$FT_WORK/b.zip" --stale-days soon
ft_eq "exit 64" "$FT_RC" 64
ft_run "upload with two arguments" "$S" upload bedrock 1.0
ft_eq "exit 64" "$FT_RC" 64
ft_run "list takes no --dry-run" "$S" list --dry-run
ft_eq "exit 64" "$FT_RC" 64
ft_eq "no request left" "$(ft_calls curl)" 0

# === delete ===================================================================
ft_run "delete an old version" "$S" delete bedrock 1.20.0
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" "REQ DELETE packages/o/generic/bedrock/1.20.0"
ft_run "delete the newest version" "$S" delete bedrock 1.26.63.1
ft_eq "exit 1" "$FT_RC" 1
ft_has "names the flag" "$FT_ERR" "--allow-newest"
ft_lacks "nothing deleted" "$(log)" "DELETE"
ft_run "delete the newest version on purpose" "$S" delete bedrock 1.26.63.1 --allow-newest
ft_eq "exit" "$FT_RC" 0
ft_has "request" "$(log)" "REQ DELETE packages/o/generic/bedrock/1.26.63.1"
ft_run "delete a version that is not there" "$S" delete bedrock 9.9
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "nothing deleted" "$(log)" "DELETE"
ft_run "delete with no version" "$S" delete bedrock
ft_eq "exit 64" "$FT_RC" 64
ft_run "delete with --dry-run" "$S" delete bedrock 1.20.0 --dry-run
ft_eq "exit 64" "$FT_RC" 64

# === the verb =================================================================
ft_run "unknown verb" "$S" frob
ft_eq "exit 64" "$FT_RC" 64
ft_run "no verb" "$S"
ft_eq "exit 64" "$FT_RC" 64

# === no tool ==================================================================
ft_tools
ft_run "no tool" "$S" list bedrock
ft_eq "exit 69" "$FT_RC" 69

ft_summary
