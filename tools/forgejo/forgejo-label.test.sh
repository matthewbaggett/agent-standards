#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-label.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-label.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-label.sh

log() { cat "$FT_WORK/calls.log"; }

fixtures() {
  # A description holds a tab and a newline. One name holds a colour code.
  ft_fixture 'repos_o_r_labels_limit_50_page_1' "$(jq -nc \
    --arg dirty "$(printf '\033[31mred\033[0m \xe2\x81\xa8x\xe2\x81\xa9 STYLE()')" \
    '[{id: 3, name: "bug", color: "d73a4a", description: "Broken\tthing\nhere"},
      {id: 4, name: "⏳in-progress", color: "#fbca04", description: null},
      {id: 5, name: $dirty, color: "ffffff", description: ""}]')"
  ft_fixture 'repos_o_r_labels_limit_50_page_2' '[{"id":6,"name":"docs","color":"0075ca","description":"Docs"}]'
  ft_fixture 'repos_o_r_labels_limit_50_page_3' '[]'
  ft_fixture 'repos_x_y_labels_limit_50_page_1' '[{"id":1,"name":"other","color":"000000","description":""}]'
  ft_fixture 'repos_x_y_labels_limit_50_page_2' '[]'
  ft_fixture 'POST_repos_o_r_labels' '{"id":9,"name":"new","color":"00ff00"}'
  ft_fixture 'PATCH_repos_o_r_labels_3' '{"id":3,"name":"renamed"}'
}

ft_tools fj tea curl
fixtures

# === list =====================================================================
ft_run "list, default" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line is tea, never fj" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "four rows over two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_eq "first row, tab and newline as spaces" "$(sed -n 1p <<<"$FT_OUT")" "$(printf '3\tbug\td73a4a\tBroken thing here')"
ft_eq "a leading # is dropped, a null description is empty" "$(sed -n 2p <<<"$FT_OUT")" "$(printf '4\t⏳in-progress\tfbca04\t')"
ft_eq "colour code, isolates, and STYLE() are gone" "$(sed -n 3p <<<"$FT_OUT")" "$(printf '5\tred x \tffffff\t')"
ft_eq "four columns on every row" "$(awk -F'\t' 'NF != 4' <<<"$FT_OUT" | wc -l | tr -d ' ')" 0
ft_clean_output "list"

FORGEJO_TOOL=curl ft_run "list, curl" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_eq "same rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4

ft_run "list with --repo" "$S" list --repo x/y
ft_eq "row" "$FT_OUT" "$(printf '1\tother\t000000\t')"
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "list, tea 404 body" "$S" list
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "list, curl fails" "$S" list
ft_eq "exit 1" "$FT_RC" 1
FORGEJO_TOOL=fj ft_run "list forced to fj" "$S" list
ft_eq "exit 69" "$FT_RC" 69

# === create ===================================================================
ft_run "create, default" "$S" create new 00ff00 --desc "A new label"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_has "request" "$(log)" 'REQ POST repos/o/r/labels {"name":"new","color":"#00ff00","description":"A new label"}'
ft_run "create, a # in the color, no description" "$S" create new '#00FF00'
ft_has "request" "$(log)" 'REQ POST repos/o/r/labels {"name":"new","color":"#00FF00"}'
FORGEJO_TOOL=curl ft_run "create, curl" "$S" create new 00ff00
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "method" "$(log)" "-X POST"
ft_run "create, the name exists" "$S" create bug 00ff00
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
ft_eq "no POST" "$(grep -cF 'REQ POST' "$FT_WORK/calls.log" || true)" 0
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "create, tea 404 body" "$S" create new 00ff00
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
STUB_TEA_FAIL=1 ft_run "create, tea fails" "$S" create new 00ff00
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback after a failed write" "$(ft_calls curl)" 0
FORGEJO_TOOL=fj ft_run "create forced to fj" "$S" create new 00ff00
ft_eq "exit 69" "$FT_RC" 69

# === rename ===================================================================
ft_run "rename, default" "$S" rename 3 renamed
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ PATCH repos/o/r/labels/3 {"name":"renamed"}'
FORGEJO_TOOL=curl ft_run "rename, curl" "$S" rename 3 renamed
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_run "rename, unknown id" "$S" rename 99 renamed
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
ft_run "rename, a name with an emoji" "$S" rename 3 "⏳in-progress"
ft_eq "exit 1 on the missing fixture only, not on the name" "$FT_RC" 0

# === no tool ==================================================================
ft_tools fj
ft_run "only fj" "$S" list
ft_eq "exit 69" "$FT_RC" 69
ft_tools
ft_run "no tools" "$S" list
ft_eq "exit 69" "$FT_RC" 69
ft_tools fj tea curl

# === usage ====================================================================
usage_case() {
  ft_run "usage: $*" "$S" "$@"
  ft_eq "exit 64 for: $*" "$FT_RC" 64
}
usage_case
usage_case nope
usage_case list extra
usage_case list --desc x
usage_case list --bogus
usage_case create
usage_case create new
usage_case create new 00ff00 extra
usage_case create "" 00ff00
usage_case create new nothex
usage_case create new fff
usage_case create new 00ff00 --desc
usage_case create "two
lines" 00ff00
usage_case create new 00ff00 --desc "two
lines"
usage_case rename
usage_case rename 3
usage_case rename x renamed
usage_case rename 3 renamed --desc x
FORGEJO_TOOL=bogus ft_run "bogus tool" "$S" list
ft_eq "exit 64" "$FT_RC" 64

# === lint =====================================================================
# `create` lints the description before any tool runs. A label name is a tag, not prose, so
# neither `create` nor `rename` lints it. `list` sends no text. The stub linter sits where the
# script looks for the real one.
ft_run "lint clean: create lints the description, not the name" "$S" create "Lint name" 00ff00 --desc "Lint description"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the description" "$(cat "$FT_WORK/linted.log")" "Lint description"
ft_lacks "linter did not read the name" "$(cat "$FT_WORK/linted.log")" "Lint name"
ft_run "rename doesn't lint" "$S" rename 3 "Lint rename"
ft_eq "exit" "$FT_RC" 0
ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""
ft_run "create without a description doesn't lint" "$S" create new 00ff00
ft_eq "exit" "$FT_RC" 0
ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""
ft_run "list doesn't lint" "$S" list
ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""

lint_blocked() {
  ft_run "lint: $*" "$S" "$@"
  ft_eq "exit 65 for: $*" "$FT_RC" 65
  ft_eq "no stdout for: $*" "$FT_OUT" ""
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
# The linter finds a problem in every text. A description still blocks. A name never reaches it,
# so a name that fails the readability check, such as ⏳in-progress, still sends.
export STUB_LINT=finding
lint_blocked create new 00ff00 --desc "Text"
ft_has "findings reach stderr" "$FT_ERR" "stub finding"
ft_run "finding: create sends a name the lint would reject" "$S" create "⏳in-new" 00ff00
ft_eq "exit 0" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "request holds the name" "$(log)" 'REQ POST repos/o/r/labels {"name":"⏳in-new","color":"#00ff00"}'
ft_run "finding: rename sends a name the lint would reject" "$S" rename 3 "⏳in-progress"
ft_eq "exit 0" "$FT_RC" 0
ft_has "request holds the name" "$(log)" 'REQ PATCH repos/o/r/labels/3 {"name":"⏳in-progress"}'
ft_run "finding: a bad name with a bad description still blocks" "$S" create "⏳in-new" 00ff00 --desc "Text"
ft_eq "exit 65" "$FT_RC" 65
ft_eq "no POST" "$(grep -cF 'REQ POST' "$FT_WORK/calls.log" || true)" 0
export STUB_LINT=broken
lint_unavailable() {
  ft_run "lint unavailable: $*" "$S" "$@"
  ft_eq "exit 69 for: $*" "$FT_RC" 69
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
lint_unavailable create new 00ff00 --desc "Text"
unset STUB_LINT
ft_linter missing
lint_unavailable create new 00ff00 --desc "Text"
ft_linter noexec
lint_unavailable create new 00ff00 --desc "Text"
ft_linter clean

ft_summary
