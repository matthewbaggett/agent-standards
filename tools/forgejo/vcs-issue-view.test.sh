#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-issue-view.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-issue-view.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-issue-view.sh
K='repos_o_r_issues_7'

ISSUE='{"number":7,"id":3990,"title":"Build it","state":"open","body":"Line one.\r\n\r\n- a\tb\n- c\n",
  "labels":[{"name":"bug"},{"name":"⏳in-progress"}],"milestone":{"title":"v2"},
  "html_url":"https://git.grey.ooo/o/r/issues/7"}'

setup_basic() { ft_fixture "$K" "$ISSUE"; }

ft_read_cases setup_basic "$S" 7

# --- the header and the body ------------------------------------------------------------------
setup_basic
ft_run "view" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "header line" "$(sed -n 1p <<<"$FT_OUT")" "$(printf '7\tBuild it\topen\tbug,⏳in-progress\tv2\t3990\thttps://git.grey.ooo/o/r/issues/7')"
ft_eq "seven header columns" "$(sed -n 1p <<<"$FT_OUT" | awk -F'\t' '{print NF}')" 7
ft_eq "a blank line follows" "$(sed -n 2p <<<"$FT_OUT")" ""
ft_eq "body line 1" "$(sed -n 3p <<<"$FT_OUT")" "Line one."
ft_eq "a blank body line stays" "$(sed -n 4p <<<"$FT_OUT")" ""
ft_eq "a tab in the body stays" "$(sed -n 5p <<<"$FT_OUT")" "$(printf -- '- a\tb')"
ft_eq "body line 4" "$(sed -n 6p <<<"$FT_OUT")" "- c"
ft_lacks "no carriage return" "$FT_OUT" $'\r'
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"

# --- no labels, no milestone, no body ------------------------------------------------------------
ft_fixture "$K" '{"number":7,"id":1,"title":"T","state":"closed","body":"","labels":[],"milestone":null,"html_url":"u"}'
ft_run "bare issue" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "header" "$(sed -n 1p <<<"$FT_OUT")" "$(printf '7\tT\tclosed\t\t\t1\tu')"
ft_fixture "$K" '{"number":7,"id":1,"title":"T","state":"open","body":null,"labels":null,"milestone":null,"html_url":"u"}'
ft_run "null body and labels" "$S" 7
ft_eq "exit" "$FT_RC" 0
setup_basic

# --- a pull request reads the same ------------------------------------------------------------------
ft_fixture 'repos_o_r_issues_8' '{"number":8,"id":4000,"title":"A PR","state":"open","body":"b","labels":[],"milestone":null,"html_url":"https://git.grey.ooo/o/r/pulls/8","pull_request":{"merged":false}}'
ft_run "a pull request" "$S" 8
ft_eq "exit" "$FT_RC" 0
ft_has "pull request url" "$FT_OUT" "pulls/8"

# --- clean output ---------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K" "$(jq -nc --arg esc "$ESC" '{number:7, id:1, title:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"),
  state:"open", body:("body " + $esc + "[1mbold" + $esc + "[0m STYLE() ⁨y⁩"), labels:[], milestone:null, html_url:"u"}')"
ft_run "clean" "$S" 7
ft_clean_output "clean"
ft_eq "header has seven columns" "$(sed -n 1p <<<"$FT_OUT" | awk -F'\t' '{print NF}')" 7
ft_has "body text kept" "$FT_OUT" "body bold"
setup_basic

# --- a server error ------------------------------------------------------------------------------------------
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "tea 404 body" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_run "not found" "$S" 99
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K" '[]'
ft_run "not an issue" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- --repo -----------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_issues_7' "$ISSUE"
ft_run "--repo" "$S" 7 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_has "asked for x/y" "$(cat "$FT_WORK/calls.log")" "repos/x/y/issues/7"

# --- usage ---------------------------------------------------------------------------------------------------------
for args in "" "x" "7 8" "7 --nope" "-7" "7 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
