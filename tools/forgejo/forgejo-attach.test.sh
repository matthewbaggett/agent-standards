#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-attach.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-attach.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-attach.sh
K='POST_repos_o_r_issues_7_assets'
export HOME="$FT_WORK/home"
mkdir -p "$HOME" "$FT_WORK/files"
: >"$HOME/.netrc"
printf 'PNGDATA' >"$FT_WORK/files/shot.png"
printf 'GIFDATA' >"$FT_WORK/files/anim.GIF"
printf 'VIDDATA' >"$FT_WORK/files/clip.mp4"
printf 'text' >"$FT_WORK/files/notes.txt"
printf 'x' >"$FT_WORK/files/script.sh"
: >"$FT_WORK/files/empty.png"
printf 'PNGDATA' >"$FT_WORK/files/bad;name.png"
head -c 100 /dev/zero >"$FT_WORK/files/big.png"
ln -sf shot.png "$FT_WORK/files/link.png"
F="$FT_WORK/files"

reply() {
  ft_fixture "$K" "{\"id\":1,\"name\":\"$1\",\"size\":7,\"browser_download_url\":\"https://git.grey.ooo/attachments/abc-$1\"}"
}

# --- an image ----------------------------------------------------------------
ft_tools fj tea curl
reply shot.png
ft_run "image on a pull request" "$S" "$F/shot.png" --pr 7
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "row" "$FT_OUT" "$(printf 'shot.png\thttps://git.grey.ooo/attachments/abc-shot.png\t![shot.png](https://git.grey.ooo/attachments/abc-shot.png)')"
ft_clean_output "image"
ft_has "posts to the assets path" "$(cat "$FT_WORK/calls.log")" "REQ POST repos/o/r/issues/7/assets"
ft_has "field name" "$(cat "$FT_WORK/calls.log")" "attachment=@shot.png;type=image/png"
ft_has "netrc" "$(cat "$FT_WORK/calls.log")" "--netrc"
ft_eq "fj not called" "$(ft_calls fj)" 0
ft_eq "tea not called" "$(ft_calls tea)" 0
ft_lacks "no token on the command line" "$(cat "$FT_WORK/calls.log")" "password"

ft_run "issue works too, repo override" "$S" "$F/shot.png" --issue 7 --repo o/r
ft_eq "exit" "$FT_RC" 0

# --- a GIF with a capital extension, and a video ------------------------------
reply anim.GIF
ft_run "gif" "$S" "$F/anim.GIF" --pr 7
ft_eq "exit" "$FT_RC" 0
ft_has "image syntax" "$FT_OUT" '![anim.GIF]('
ft_has "gif type" "$(cat "$FT_WORK/calls.log")" "type=image/gif"

reply clip.mp4
ft_run "video" "$S" "$F/clip.mp4" --pr 7
ft_eq "exit" "$FT_RC" 0
ft_has "plain link" "$FT_OUT" "$(printf '\t[clip.mp4](https://git.grey.ooo/attachments/abc-clip.mp4)')"
ft_lacks "no image bang" "$FT_OUT" '![clip.mp4]'

# --- refused files send nothing ------------------------------------------------
for bad in notes.txt script.sh empty.png 'bad;name.png' link.png nothere.png; do
  ft_run "refuse $bad" "$S" "$F/$bad" --pr 7
  ft_eq "exit 64 for $bad" "$FT_RC" 64
  ft_eq "no stdout for $bad" "$FT_OUT" ""
  ft_eq "no call for $bad" "$(ft_calls curl)" 0
done
ft_run "not an image" "$S" "$F/notes.txt" --pr 7
ft_has "clear message" "$FT_ERR" "not an image, a GIF, or a video"

ft_run "too big" "$S" "$F/big.png" --pr 7 --max-bytes 50
ft_eq "exit 64" "$FT_RC" 64
ft_has "size message" "$FT_ERR" "over the limit of 50 bytes"
ft_eq "no call" "$(ft_calls curl)" 0
reply big.png
ft_run "at the limit" "$S" "$F/big.png" --pr 7 --max-bytes 100
ft_eq "exit 0 at the limit" "$FT_RC" 0

# --- usage errors --------------------------------------------------------------
ft_run "no number" "$S" "$F/shot.png"
ft_eq "exit 64" "$FT_RC" 64
ft_run "two numbers" "$S" "$F/shot.png" --pr 7 --issue 8
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad number" "$S" "$F/shot.png" --pr seven
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad max" "$S" "$F/shot.png" --pr 7 --max-bytes 0
ft_eq "exit 64" "$FT_RC" 64
ft_run "no file" "$S" --pr 7
ft_eq "exit 64" "$FT_RC" 64
ft_run "unknown flag" "$S" "$F/shot.png" --pr 7 --nope
ft_eq "exit 64" "$FT_RC" 64

# --- tools ---------------------------------------------------------------------
ft_tools fj tea
ft_run "no curl" "$S" "$F/shot.png" --pr 7
ft_eq "exit 69 without curl" "$FT_RC" 69
ft_tools fj tea curl
FORGEJO_TOOL=tea ft_run "forced tea" "$S" "$F/shot.png" --pr 7
ft_eq "exit 69 forced tea" "$FT_RC" 69
reply shot.png
FORGEJO_TOOL=curl ft_run "forced curl" "$S" "$F/shot.png" --pr 7
ft_eq "exit 0 forced curl" "$FT_RC" 0
rm "$HOME/.netrc"
ft_run "no netrc" "$S" "$F/shot.png" --pr 7
ft_eq "exit 69 without netrc" "$FT_RC" 69
ft_eq "no call without netrc" "$(ft_calls curl)" 0
: >"$HOME/.netrc"

# --- a failed call -------------------------------------------------------------
STUB_CURL_FAIL=1 ft_run "curl fails" "$S" "$F/shot.png" --pr 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_eq "one attempt only" "$(ft_calls curl)" 1
ft_has "message" "$FT_ERR" "upload of shot.png"
ft_fixture "$K" '{"id":1}'
ft_run "no address in the answer" "$S" "$F/shot.png" --pr 7
ft_eq "exit 1 no address" "$FT_RC" 1

ft_summary
