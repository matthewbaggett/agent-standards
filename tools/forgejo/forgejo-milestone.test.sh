#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-milestone.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-milestone.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-milestone.sh

log() { cat "$FT_WORK/calls.log"; }

fixtures() {
  ft_fixture 'repos_o_r_milestones_state_open_limit_50_page_1' \
    '[{"id":9,"title":"v1","state":"open","open_issues":3,"closed_issues":4,"due_on":"2026-11-01T00:00:00Z","description":"First"}]'
  ft_fixture 'repos_o_r_milestones_state_open_limit_50_page_2' '[]'
  ft_fixture 'repos_o_r_milestones_state_closed_limit_50_page_1' \
    '[{"id":8,"title":"v0","state":"closed","open_issues":0,"closed_issues":7,"due_on":null,"description":""}]'
  ft_fixture 'repos_o_r_milestones_state_closed_limit_50_page_2' '[]'
  # Page 1 of "all" holds a title with a tab, and a description with a newline, a tab, and a CR.
  ft_fixture 'repos_o_r_milestones_state_all_limit_50_page_1' "$(jq -nc \
    --arg dirty "$(printf 'a\tb \033[31mred\033[0m \xe2\x81\xa8x\xe2\x81\xa9 STYLE()')" \
    '[{id: 9, title: "v1", state: "open", open_issues: 3, closed_issues: 4, due_on: "2026-11-01T00:00:00Z", description: "line one\nline\ttwo\r\nthree"},
      {id: 8, title: "v0", state: "closed", open_issues: 0, closed_issues: 7, due_on: null, description: null},
      {id: 7, title: $dirty, state: "open", open_issues: 1, closed_issues: 0, due_on: null, description: ""}]')"
  ft_fixture 'repos_o_r_milestones_state_all_limit_50_page_2' '[{"id":6,"title":"v-2","state":"open","open_issues":0,"closed_issues":0,"due_on":null,"description":""}]'
  ft_fixture 'repos_o_r_milestones_state_all_limit_50_page_3' '[]'
  ft_fixture 'repos_x_y_milestones_state_open_limit_50_page_1' '[{"id":1,"title":"other","state":"open","open_issues":0,"closed_issues":0,"due_on":null}]'
  ft_fixture 'repos_x_y_milestones_state_open_limit_50_page_2' '[]'
  ft_fixture 'POST_repos_o_r_milestones' '{"id":12,"title":"new"}'
}

ft_tools fj tea curl
fixtures

# === list =====================================================================
ft_run "list, default is open" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line is tea, never fj" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "one row" "$FT_OUT" "$(printf '9\tv1\topen\t3\t4\t2026-11-01')"
ft_clean_output "list"

ft_run "list, closed" "$S" list --state closed
ft_eq "row with an empty due" "$FT_OUT" "$(printf '8\tv0\tclosed\t0\t7\t')"

ft_run "list, all, over two pages" "$S" list --state all
ft_eq "exit" "$FT_RC" 0
ft_eq "four rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 4
ft_eq "six columns on every row" "$(awk -F'\t' 'NF != 6' <<<"$FT_OUT" | wc -l | tr -d ' ')" 0
ft_eq "tab, colour code, isolates, and STYLE() are gone" "$(sed -n 3p <<<"$FT_OUT" | cut -f2)" "a b red x "
ft_clean_output "list all"

FORGEJO_TOOL=curl ft_run "list, curl" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_run "list with --repo" "$S" list --repo x/y
ft_eq "row" "$FT_OUT" "$(printf '1\tother\topen\t0\t0\t')"
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "list, tea 404 body" "$S" list
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback to curl" "$(ft_calls curl)" 0
STUB_CURL_FAIL=1 FORGEJO_TOOL=curl ft_run "list, curl fails" "$S" list
ft_eq "exit 1" "$FT_RC" 1
FORGEJO_TOOL=fj ft_run "list forced to fj" "$S" list
ft_eq "exit 69" "$FT_RC" 69

# === view =====================================================================
ft_run "view by title" "$S" view v1
ft_eq "exit" "$FT_RC" 0
ft_eq "row with the description, newline as \\n" "$FT_OUT" "$(printf '9\tv1\topen\t3\t4\t2026-11-01\tline one\\nline two\\nthree')"
ft_run "view by id" "$S" view 8
ft_eq "a closed milestone, an empty description" "$FT_OUT" "$(printf '8\tv0\tclosed\t0\t7\t\t')"
ft_run "view, a milestone on page 2" "$S" view v-2
ft_eq "exit" "$FT_RC" 0
ft_run "view, unknown" "$S" view nope
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no output" "$FT_OUT" ""
FORGEJO_TOOL=curl ft_run "view, curl" "$S" view v1
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"

# === create ===================================================================
ft_run "create, title only" "$S" create new
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_has "request" "$(log)" 'REQ POST repos/o/r/milestones {"title":"new"}'
ft_run "create, due and description" "$S" create new --due 2026-12-31 --desc "A new one"
ft_has "request" "$(log)" 'REQ POST repos/o/r/milestones {"title":"new","description":"A new one","due_on":"2026-12-31T00:00:00Z"}'
FORGEJO_TOOL=curl ft_run "create, curl" "$S" create new
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "method" "$(log)" "-X POST"
ft_run "create, the title exists" "$S" create v0
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok
ft_eq "no POST" "$(grep -cF 'REQ POST' "$FT_WORK/calls.log" || true)" 0
STUB_TEA_FAIL=1 ft_run "create, tea fails" "$S" create new
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no fallback" "$(ft_calls curl)" 0
FORGEJO_TOOL=fj ft_run "create forced to fj" "$S" create new
ft_eq "exit 69" "$FT_RC" 69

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
usage_case list --state
usage_case list --state bogus
usage_case list --due 2026-12-31
usage_case list --bogus
usage_case view
usage_case view a b
usage_case view v1 --state all
usage_case create
usage_case create a b
usage_case create ""
usage_case create new --due
usage_case create new --due 2026-13-45
usage_case create new --due 31-12-2026
usage_case create new --due 2026-02-31
usage_case create new --desc
usage_case create "two
lines"
usage_case create new --desc "two
lines"
FORGEJO_TOOL=bogus ft_run "bogus tool" "$S" list
ft_eq "exit 64" "$FT_RC" 64

# === lint =====================================================================
# `create` lints the title and the description before any tool runs. `list` and `view` send no
# text. The stub linter sits where the script looks for the real one.
ft_run "lint clean: create lints the title and the description" "$S" create "Lint title" --desc "Lint description"
ft_eq "exit" "$FT_RC" 0
ft_has "linter read the title" "$(cat "$FT_WORK/linted.log")" "Lint title"
ft_has "linter read the description" "$(cat "$FT_WORK/linted.log")" "Lint description"
ft_run "view doesn't lint" "$S" view v1
ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""

lint_blocked() {
  ft_run "lint: $*" "$S" "$@"
  ft_eq "exit 65 for: $*" "$FT_RC" 65
  ft_eq "no stdout for: $*" "$FT_OUT" ""
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
lint_unavailable() {
  ft_run "lint unavailable: $*" "$S" "$@"
  ft_eq "exit 69 for: $*" "$FT_RC" 69
  ft_eq "no tool ran for: $*" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
}
export STUB_LINT=finding
lint_blocked create new
lint_blocked create new --desc "Text"
ft_has "findings reach stderr" "$FT_ERR" "stub finding"
export STUB_LINT=broken
lint_unavailable create new
unset STUB_LINT
ft_linter missing
lint_unavailable create new
ft_linter noexec
lint_unavailable create new --desc "Text"
ft_linter clean

ft_summary
