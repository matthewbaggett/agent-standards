#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-pr-status.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-pr-status.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-pr-status.sh
SHA=0123456789abcdef0123456789abcdef01234567
KP='repos_o_r_pulls_7'
KS1="repos_o_r_commits_${SHA}_statuses_limit_50_page_1"
KS2="repos_o_r_commits_${SHA}_statuses_limit_50_page_2"

# pr <state> <draft> <mergeable> <merged> <conflicts-json>
pr() {
  jq -nc --arg sha "$SHA" --arg state "$1" --argjson draft "$2" --argjson mergeable "$3" \
    --argjson merged "$4" --argjson conflicts "$5" \
    '{number:7, state:$state, draft:$draft, mergeable:$mergeable, merged:$merged, conflicted_files:$conflicts,
      html_url:"https://git.grey.ooo/o/r/pulls/7", head:{sha:$sha, ref:"feat/x"}}'
}
# st <id> <context> <status>...: a list of statuses. Arguments come in triples.
st() {
  local rows=()
  while [ $# -gt 0 ]; do
    rows+=("$(jq -nc --argjson id "$1" --arg c "$2" --arg s "$3" '{id:$id, context:$c, status:$s, target_url:""}')")
    shift 3
  done
  printf '%s\n' "${rows[@]}" | jq -sc .
}

setup_basic() {
  ft_fixture "$KP" "$(pr open false true false null)"
  ft_fixture "$KS1" "$(st 3 lint success 2 build success 1 test success)"
  ft_fixture "$KS2" '[]'
}

ft_read_cases setup_basic "$S" 7

# --- the row ------------------------------------------------------------------------------
setup_basic
ft_run "open, green" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "one row" "$FT_OUT" "$(printf 'open\tfalse\ttrue\t\tsuccess\t%s\thttps://git.grey.ooo/o/r/pulls/7' "$SHA")"
ft_eq "seven columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 7

ft_fixture "$KP" "$(pr open true false false null)"
ft_run "a draft that cannot merge" "$S" 7
ft_has "draft true, mergeable false" "$FT_OUT" "$(printf 'open\ttrue\tfalse\t\t')"

ft_fixture "$KP" "$(pr open false false false '["a.txt","dir/b.txt"]')"
ft_run "conflicted files" "$S" 7
ft_has "the paths, comma-separated" "$FT_OUT" "$(printf 'open\tfalse\tfalse\ta.txt,dir/b.txt\tsuccess')"

ft_fixture "$KP" "$(pr closed false false true null)"
ft_run "merged" "$S" 7
ft_has "state merged" "$FT_OUT" "merged"$'\t'
ft_fixture "$KP" "$(pr closed false false false null)"
ft_run "closed, not merged" "$S" 7
ft_has "state closed" "$FT_OUT" "closed"$'\t'

# --- the CI word: the worst newest status wins --------------------------------------------------
setup_basic
ci_of() { ft_fixture "$KS1" "$1"; ft_run "ci: $2" "$S" 7; ft_eq "ci for $2" "$(cut -f5 <<<"$FT_OUT")" "$2"; }
ci_of "$(st 3 lint success 2 build failure)" failure
ci_of "$(st 3 lint success 2 build error)" failure
ci_of "$(st 3 lint success 2 build pending)" pending
ci_of "$(st 3 lint warning 2 build success)" warning
ci_of "$(st 3 lint pending 2 build warning)" pending
ci_of "$(st 3 lint success)" success
ci_of '[]' none
# The older row of a context does not count. "lint" failed once, then passed.
ci_of "$(st 5 lint success 4 build success 1 lint failure)" success
# A newer failure beats an older success.
ci_of "$(st 5 lint failure 1 lint success)" failure
# A re-run: an old pending row sits under the real outcome.
ci_of "$(st 6 lint success 2 lint pending)" success

# --- two pages of statuses -------------------------------------------------------------------
ft_fixture "$KS1" "$(jq -nc '[range(0;50) | {id:(1000-.), status:"success", context:"job-\(.)", target_url:""}]')"
ft_fixture "$KS2" "$(jq -nc '[{id:5, status:"failure", context:"job-late", target_url:""}]')"
ft_fixture "repos_o_r_commits_${SHA}_statuses_limit_50_page_3" '[]'
ft_run "a failure on page two" "$S" 7
ft_eq "ci failure from page two" "$(cut -f5 <<<"$FT_OUT")" failure
setup_basic

# --- clean output ------------------------------------------------------------------------------
jq -nc --arg sha "$SHA" --arg esc $'\033' '{number:7, state:"open", draft:false, mergeable:true, merged:false,
  conflicted_files:["a\tb\nc"], html_url:"https://git.grey.ooo/o/r/pulls/7", head:{sha:$sha}}' >"$FT_WORK/fix/$KP.json"
ft_run "clean" "$S" 7
ft_clean_output "clean"
ft_eq "still one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
setup_basic

# --- a server error ---------------------------------------------------------------------------------
STUB_TEA_404=1 ft_run "tea 404 body" "$S" 7
ft_eq "an unforced tea 404 falls to curl, which has the fixture" "$FT_RC" 0
ft_has "curl answered" "$FT_ERR" "forgejo: tool=curl"
STUB_TEA_404=1 FORGEJO_TOOL=tea ft_run "forced tea 404 body" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_eq "no stdout" "$FT_OUT" ""
ft_run "pull request not found" "$S" 8
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$KP" '{"number":7,"state":"open"}'
ft_run "a body with no head" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$KP" "$(pr open false true false null | jq -c '.head.sha = ""')"
ft_run "a body with an empty head sha" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- --pushed ------------------------------------------------------------------------------------------
KC="repos_o_r_git_commits_${SHA}"
ft_fixture "$KC" '{"sha":"x","created":"2026-10-17T09:00:00Z","commit":{"committer":{"date":"2026-10-17T10:00:00Z"}}}'
ft_run "--pushed" "$S" 7 --pushed
ft_eq "exit 0" "$FT_RC" 0
ft_eq "eight columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 8
ft_eq "the committer date" "$(cut -f8 <<<"$FT_OUT")" "2026-10-17T10:00:00Z"
ft_fixture "$KC" '{"sha":"x","created":"2026-10-17T09:00:00Z"}'
ft_run "--pushed, no committer date" "$S" 7 --pushed
ft_eq "falls back to created" "$(cut -f8 <<<"$FT_OUT")" "2026-10-17T09:00:00Z"
ft_fixture "$KC" '{"sha":"x"}'
ft_run "--pushed, no date at all" "$S" 7 --pushed
ft_eq "eight columns, last one empty" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 8
ft_eq "empty date" "$(cut -f8 <<<"$FT_OUT")" ""
setup_basic
ft_run "no --pushed" "$S" 7
ft_eq "still seven columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 7

# --- --repo -------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_pulls_7' "$(pr open false true false null)"
ft_fixture "repos_x_y_commits_${SHA}_statuses_limit_50_page_1" "$(st 1 lint success)"
ft_fixture "repos_x_y_commits_${SHA}_statuses_limit_50_page_2" '[]'
ft_run "--repo" "$S" 7 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_has "asked for x/y" "$(cat "$FT_WORK/calls.log")" "repos/x/y/pulls/7"

# --- usage ---------------------------------------------------------------------------------------------
for args in "" "x" "7 8" "7 --nope" "-7" "7 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
