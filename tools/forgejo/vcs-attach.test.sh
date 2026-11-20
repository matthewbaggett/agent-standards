#!/usr/bin/env bash
# Test table for tools/forgejo/vcs-attach.sh. Stubs `curl` on PATH. See forgejo-test-lib.sh.
#
# Usage: tools/forgejo/vcs-attach.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=vcs-attach.sh

log() { cat "$FT_WORK/calls.log"; }

# A curl stub that logs its arguments and the config file it gets. An asset call answers with a
# download address. A comment call answers with an empty object.
#   STUB_FAIL=assets|comments   that call exits 22, as `curl --fail-with-body` does on a 4xx
ft_make_attach_curl() {
  cat >"$FT_WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >>"$FT_WORK/calls.log"
cfg=""
prev=""
for a in "$@"; do
  [ "$prev" = --config ] && cfg="$a"
  prev="$a"
done
[ -z "$cfg" ] || echo "CONFIG $(cat "$cfg")" >>"$FT_WORK/calls.log"
case "$*" in
  *"/comments"*)
    [ "${STUB_FAIL:-}" != comments ] || exit 22
    cat >>"$FT_WORK/calls.log"
    echo '{}' ;;
  *)
    [ "${STUB_FAIL:-}" != assets ] || exit 22
    last="${!#}"
    name="${last##*name=}"
    printf '{"browser_download_url":"https://git.grey.ooo/attachments/%s"}' "$name" ;;
esac
STUB
  chmod +x "$FT_WORK/bin/curl"
}

ft_tools
ft_make_attach_curl

export HOME="$FT_WORK/home"
mkdir -p "$HOME"
printf 'secret-token-value\n' >"$FT_WORK/token"
export FORGEJO_TOKEN_FILE="$FT_WORK/token"
printf 'png' >"$FT_WORK/a.png"
printf 'png' >"$FT_WORK/b.png"

# === upload ===================================================================
ft_run "one file" "$S" 7 "$FT_WORK/a.png" --repo o/r
ft_eq "exit 0" "$FT_RC" 0
ft_has "name and address" "$FT_OUT" "a.png	https://git.grey.ooo/attachments/a.png"
ft_has "assets route" "$(log)" "https://git.grey.ooo/api/v1/repos/o/r/issues/7/assets?name=a.png"
ft_lacks "no comment without the flag" "$(log)" "/comments"
ft_lacks "the token is not in an argument" "$(grep '^curl ' "$FT_WORK/calls.log")" "secret-token-value"
ft_has "the token is in the config" "$(log)" "CONFIG header = \"Authorization: token secret-token-value\""

ft_run "two files and a comment" "$S" 7 "$FT_WORK/a.png" "$FT_WORK/b.png" --repo o/r --comment --title "Shots"
ft_eq "exit 0" "$FT_RC" 0
ft_has "second file" "$FT_OUT" "b.png	https://git.grey.ooo/attachments/b.png"
ft_has "comment line" "$FT_OUT" "comment posted"
ft_has "comment body has the title" "$(log)" '"body":"Shots\n'
ft_has "comment body embeds the image" "$(log)" '![b.png](https://git.grey.ooo/attachments/b.png)'

ft_run "repo from origin" "$S" 3 "$FT_WORK/a.png"
ft_has "origin repo" "$(log)" "/repos/o/r/issues/3/assets"

# === failures =================================================================
STUB_FAIL=assets ft_run "upload fails" "$S" 7 "$FT_WORK/a.png" --repo o/r
ft_eq "exit 1" "$FT_RC" 1
ft_has "names the file" "$FT_ERR" "the upload of a.png failed"

STUB_FAIL=comments ft_run "comment fails" "$S" 7 "$FT_WORK/a.png" --repo o/r --comment
ft_eq "exit 1" "$FT_RC" 1
ft_has "says so" "$FT_ERR" "the comment failed"

(
  export FORGEJO_TOKEN_FILE="$FT_WORK/none"
  ft_run "no token" "$S" 7 "$FT_WORK/a.png" --repo o/r
  ft_eq "exit 69" "$FT_RC" 69
  ft_lacks "no request" "$(log)" "curl "
)

# === usage ====================================================================
ft_run "no arguments" "$S"
ft_eq "exit 64" "$FT_RC" 64
ft_run "no file" "$S" 7
ft_eq "exit 64" "$FT_RC" 64
ft_run "index is not a number" "$S" abc "$FT_WORK/a.png"
ft_eq "exit 64" "$FT_RC" 64
ft_run "unknown flag" "$S" 7 "$FT_WORK/a.png" --frob
ft_eq "exit 64" "$FT_RC" 64
ft_run "missing file" "$S" 7 "$FT_WORK/none.png"
ft_eq "exit 64" "$FT_RC" 64
ft_lacks "no request for a missing file" "$(log)" "curl "

ft_summary
