#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-issue-new.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-issue-new.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-issue-new.sh
P='repos_o_r_issues_sort_created_direction_desc'
OPEN="${P}_state_open_type_issues_limit_50"
ALL="${P}_state_all_limit_50"

ROWS='[
 {"number":9,"title":"Nine","user":{"login":"ann"}},
 {"number":8,"title":"Eight\tTab","user":{"login":"bot"},"pull_request":{"merged":false}},
 {"number":6,"title":"Six","user":{"login":"cy"}},
 {"number":4,"title":"Four","user":{"login":"dee"}}
]'

setup_basic() {
  ft_fixture "${OPEN}_page_1" "$ROWS"
  ft_fixture "${ALL}_page_1" "$ROWS"
  ft_fixture "${P}_state_all_limit_1" "$(jq -c '.[0:1]' <<<"$ROWS")"
}

ft_read_cases setup_basic "$S" 5

# --- the rows --------------------------------------------------------------------------------
setup_basic
ft_run "newer than 5, issues" "$S" 5
ft_eq "exit" "$FT_RC" 0
ft_eq "rows above the mark, newest first" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "9 8 6 "
ft_has "row 9" "$FT_OUT" "$(printf '9\tissue\tann\tNine')"
ft_has "asks for issues only" "$(cat "$FT_WORK/calls.log")" "type=issues"
ft_has "asks newest first" "$(cat "$FT_WORK/calls.log")" "sort=created&direction=desc"
ft_eq "four columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "4 "
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_run "mark above every row" "$S" 9
ft_eq "exit" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""

ft_run "any kind, all states" "$S" 5 --state all --kind any
ft_eq "exit" "$FT_RC" 0
ft_has "a pull request row" "$FT_OUT" "$(printf '8\tpr\tbot\tEight Tab')"
ft_has "an issue row" "$FT_OUT" "$(printf '9\tissue\tann\tNine')"
ft_has "state all" "$(cat "$FT_WORK/calls.log")" "state=all"

# --- paging: stop at the first page that holds the mark ----------------------------------------------
mk() { jq -nc --argjson a "$1" --argjson b "$2" '[range($a;$b) | {number:(1000-.), title:"t", user:{login:"u"}}]'; }
ft_fixture "${OPEN}_page_1" "$(mk 0 50)"
ft_fixture "${OPEN}_page_2" "$(mk 50 100)"
ft_fixture "${OPEN}_page_3" "$(mk 100 150)"
: >"$FT_WORK/calls.log"
ft_run "paging stops at the mark" "$S" 901
ft_eq "exit" "$FT_RC" 0
ft_eq "rows 1000 down to 902" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 99
ft_eq "two pages read, not three" "$(grep -c 'REQ GET' "$FT_WORK/calls.log" | tr -d ' ')" 2
setup_basic

# --- the high-water mark ---------------------------------------------------------------------------------
ft_run "top" "$S" --top
ft_eq "exit" "$FT_RC" 0
ft_eq "the highest index" "$FT_OUT" "9"
ft_has "one request, any kind and state" "$(cat "$FT_WORK/calls.log")" "state=all&limit=1"
ft_fixture "${P}_state_all_limit_1" '[]'
ft_run "top of an empty tracker" "$S" --top
ft_eq "zero" "$FT_OUT" "0"
setup_basic

# --- clean output ----------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "${OPEN}_page_1" "$(jq -nc --arg esc "$ESC" '[{number:7, title:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩"), user:{login:"u"}}]')"
ft_run "clean" "$S" 5
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
setup_basic

# --- a server error --------------------------------------------------------------------------------------
ft_fixture "${OPEN}_page_1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S" 5
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- --repo ---------------------------------------------------------------------------------------------
ft_fixture "repos_x_y_issues_sort_created_direction_desc_state_open_type_issues_limit_50_page_1" "$ROWS"
ft_run "--repo" "$S" 5 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 3

# --- usage ------------------------------------------------------------------------------------------------
for args in "" "nope" "5 6" "5 --state" "5 --state closed" "5 --kind" "5 --kind pr" "5 --bogus" "--top 5" "5 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
