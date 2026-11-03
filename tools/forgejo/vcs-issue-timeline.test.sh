#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-issue-timeline.sh. Stubs `fj`, `tea`, and `curl` on PATH.
# See forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-issue-timeline.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-issue-timeline.sh
K1='repos_o_r_issues_7_timeline_limit_50_page_1'
K2='repos_o_r_issues_7_timeline_limit_50_page_2'

# Events in no order. Real events from git.grey.ooo: the label body is "1" for added and empty
# for removed, and a push body is JSON text.
EVENTS='[
 {"id":30,"type":"label","created_at":"2026-10-04T03:37:28Z","user":{"login":"geusebio"},"body":"","label":{"name":"⏳in-progress"}},
 {"id":10,"type":"label","created_at":"2026-10-04T03:34:32Z","user":{"login":"geusebio"},"body":"1","label":{"name":"⏳in-progress"}},
 {"id":20,"type":"comment","created_at":"2026-10-04T03:36:00Z","user":{"login":"ann"},"body":"First line.\r\nSecond\tline."},
 {"id":40,"type":"change_title","created_at":"2026-10-04T03:40:00Z","user":{"login":"geusebio"},"body":"","old_title":"WIP: Old","new_title":"New"},
 {"id":50,"type":"pull_push","created_at":"2026-10-04T03:41:00Z","user":{"login":"geusebio"},"body":"{\"is_force_push\":false,\"commit_ids\":[\"aaa111\",\"bbb222\"]}"},
 {"id":51,"type":"pull_push","created_at":"2026-10-04T03:42:00Z","user":{"login":"geusebio"},"body":"{\"is_force_push\":true,\"commit_ids\":[\"ccc333\"]}"},
 {"id":52,"type":"pull_push","created_at":"2026-10-04T03:43:00Z","user":{"login":"geusebio"},"body":"not json"},
 {"id":60,"type":"commit_ref","created_at":"2026-10-04T03:44:00Z","user":{"login":"geusebio"},"body":"","ref_commit_sha":"ddd444"},
 {"id":70,"type":"merge_pull","created_at":"2026-10-04T03:45:00Z","user":{"login":"geusebio"},"body":null},
 {"id":80,"type":"add_time_manual","created_at":"2026-10-04T03:46:00Z","user":{"login":"geusebio"},"body":"4 minutes"}
]'

setup_basic() {
  ft_fixture "$K1" "$EVENTS"
  # This Forgejo answers `null`, not `[]`, for a page past the end.
  ft_fixture "$K2" 'null'
}

ft_read_cases setup_basic "$S" 7

# --- the rows ------------------------------------------------------------------------------------
setup_basic
ft_run "timeline" "$S" 7
ft_eq "exit" "$FT_RC" 0
ft_eq "ten rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 10
ft_eq "oldest first" "$(cut -f1 <<<"$FT_OUT" | tr '\n' ' ')" "10 20 30 40 50 51 52 60 70 80 "
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT" | sort -u | tr '\n' ' ')" "5 "
ft_has "label added" "$FT_OUT" "$(printf '10\t2026-10-04T03:34:32Z\tlabel\tgeusebio\t+⏳in-progress')"
ft_has "label removed" "$FT_OUT" "$(printf '30\t2026-10-04T03:37:28Z\tlabel\tgeusebio\t-⏳in-progress')"
ft_has "comment on one line" "$FT_OUT" "$(printf '20\t2026-10-04T03:36:00Z\tcomment\tann\tFirst line.\\nSecond line.')"
ft_has "title change" "$FT_OUT" "$(printf 'change_title\tgeusebio\tWIP: Old -> New')"
ft_has "push" "$FT_OUT" "$(printf 'pull_push\tgeusebio\tpush aaa111,bbb222')"
ft_has "force push" "$FT_OUT" "$(printf 'pull_push\tgeusebio\tforce-push ccc333')"
ft_has "a push body that is not JSON stays as text" "$FT_OUT" "$(printf 'pull_push\tgeusebio\tnot json')"
ft_has "commit ref" "$FT_OUT" "$(printf 'commit_ref\tgeusebio\tddd444')"
ft_has "no text, no detail" "$FT_OUT" "$(printf '70\t2026-10-04T03:45:00Z\tmerge_pull\tgeusebio\t')"
ft_has "time" "$FT_OUT" "$(printf 'add_time_manual\tgeusebio\t4 minutes')"
ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
ft_eq "stopped at the null page" "$(grep -c '^REQ GET .*page=' "$FT_WORK/calls.log" | tr -d ' ' || true)" 2

# --- a null first page, and an empty one ---------------------------------------------------------------
ft_fixture "$K1" 'null'
ft_run "null timeline" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
ft_fixture "$K1" '[]'
ft_run "empty timeline" "$S" 7
ft_eq "exit 0" "$FT_RC" 0
ft_eq "no rows" "$FT_OUT" ""
setup_basic

# --- paging --------------------------------------------------------------------------------------------
mk() { jq -nc --argjson a "$1" --argjson b "$2" '[range($a;$b) | {id:., type:"comment", created_at:"2026-10-04T00:00:00Z", user:{login:"u"}, body:"b"}]'; }
ft_fixture "$K1" "$(mk 0 50)"
ft_fixture "$K2" "$(mk 50 53)"
ft_fixture 'repos_o_r_issues_7_timeline_limit_50_page_3' 'null'
ft_run "paging" "$S" 7
ft_eq "rows from two pages" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 53
ft_fixture "$K2" "$(mk 0 50)"
ft_run "a repeated page" "$S" 7
ft_eq "rows read once" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 50
setup_basic

# --- clean output -----------------------------------------------------------------------------------------
ESC=$'\033'
ft_fixture "$K1" "$(jq -nc --arg esc "$ESC" '[{id:1, type:"comment", created_at:"2026-10-04T00:00:00Z", user:{login:"u"},
  body:("a\tb\nc " + $esc + "[31mred" + $esc + "[0m STYLE() ⁨x⁩\r")}]')"
ft_run "clean" "$S" 7
ft_clean_output "clean"
ft_eq "one row" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 1
ft_eq "five columns" "$(awk -F'\t' '{print NF}' <<<"$FT_OUT")" 5
setup_basic

# --- a server error ------------------------------------------------------------------------------------------
ft_fixture "$K1" '{"message":"nope","url":"u","errors":[]}'
ft_run "error body" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
ft_fixture "$K1" '{"not":"a list"}'
ft_run "not a list" "$S" 7
ft_eq "exit 1" "$FT_RC" 1
setup_basic

# --- --repo -----------------------------------------------------------------------------------------------------
ft_fixture 'repos_x_y_issues_7_timeline_limit_50_page_1' "$EVENTS"
ft_fixture 'repos_x_y_issues_7_timeline_limit_50_page_2' 'null'
ft_run "--repo" "$S" 7 --repo x/y
ft_eq "exit 0" "$FT_RC" 0
ft_eq "rows" "$(wc -l <<<"$FT_OUT" | tr -d ' ')" 10

# --- usage -------------------------------------------------------------------------------------------------------
for args in "" "x" "7 8" "7 --nope" "-7" "7 --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done

ft_summary
