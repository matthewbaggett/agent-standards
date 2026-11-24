#!/usr/bin/env bash
# Test table for tools/forgejo/vcs-feedback.sh. A stub `curl` serves Forgejo fixtures and a stub
# `gh` serves GitHub fixtures.
#
# Usage: tools/forgejo/vcs-feedback.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools curl

S=vcs-feedback.sh
P=repos_o_r

# --- Forgejo -----------------------------------------------------------------------------------
ft_fixture user '{"login":"matt"}'
ft_fixture "${P}_pulls_state_open_limit_50_page_1" '[
 {"number":7,"user":{"login":"matt"},"assignees":[],"requested_reviewers":[]},
 {"number":8,"user":{"login":"sam"},"assignees":[{"login":"matt"}],"requested_reviewers":[]},
 {"number":9,"user":{"login":"sam"},"assignees":[],"requested_reviewers":[]}]'
ft_fixture "${P}_issues_7_comments_limit_50_page_1" '[
 {"id":101,"user":{"login":"sam"},"created_at":"2026-11-24T10:00:00Z","body":"please rename\nthis"},
 {"id":102,"user":{"login":"matt"},"created_at":"2026-11-24T10:05:00Z","body":"my own reply"},
 {"id":103,"user":{"login":"robot"},"created_at":"2026-11-24T10:06:00Z","body":"patrol: parked head=abc reason=x"}]'
ft_fixture "${P}_pulls_7_reviews_limit_50_page_1" '[
 {"id":55,"user":{"login":"sam"},"state":"REQUEST_CHANGES","body":"needs a test","submitted_at":"2026-11-24T11:00:00Z","comments_count":1},
 {"id":56,"user":{"login":"sam"},"state":"PENDING","body":"draft","submitted_at":"2026-11-24T11:01:00Z","comments_count":0},
 {"id":57,"user":{"login":"kim"},"state":"COMMENT","body":"","submitted_at":"2026-11-24T11:02:00Z","comments_count":0}]'
ft_fixture "${P}_pulls_7_reviews_55_comments_limit_50_page_1" '[
 {"id":201,"user":{"login":"sam"},"created_at":"2026-11-24T11:00:05Z","body":"typo","path":"a/b.php","position":12}]'
for n in 8 9; do
  ft_fixture "${P}_issues_${n}_comments_limit_50_page_1" '[]'
  ft_fixture "${P}_pulls_${n}_reviews_limit_50_page_1" '[]'
done
ft_fixture "${P}_issues_8_comments_limit_50_page_1" '[{"id":301,"user":{"login":"sam"},"created_at":"2026-11-24T12:00:00Z","body":"ping"}]'

ft_run "default scope: written by me or assigned to me" "$S" list
ft_eq "exit 0" "$FT_RC" 0
ft_has "thread comment, newline escaped" "$FT_OUT" $'7\tcomment\t101\tsam\t2026-11-24T10:00:00Z\t-\t-\tplease rename\\nthis'
ft_has "review that asks for changes" "$FT_OUT" $'7\treview\t55\tsam\t2026-11-24T11:00:00Z\tchanges_requested\t-\tneeds a test'
ft_has "inline comment" "$FT_OUT" $'7\tinline\t201\tsam\t2026-11-24T11:00:05Z\t-\ta/b.php:12\ttypo'
ft_has "assigned pull request" "$FT_OUT" $'8\tcomment\t301\tsam'
ft_lacks "own comment dropped" "$FT_OUT" "my own reply"
ft_lacks "park line dropped" "$FT_OUT" "patrol: parked"
ft_lacks "pending review dropped" "$FT_OUT" "draft"
ft_lacks "empty comment review dropped" "$FT_OUT" "kim"
ft_lacks "pull request of nobody I know" "$FT_OUT" $'9\t'

ft_run "include-self keeps own text" "$S" list --pr 7 --include-self
ft_has "own comment kept" "$FT_OUT" "my own reply"
ft_has "park line kept" "$FT_OUT" "patrol: parked"

ft_run "--pr limits the scope" "$S" list --pr 8
ft_lacks "no pull request 7" "$FT_OUT" $'7\t'
ft_has "pull request 8" "$FT_OUT" $'8\tcomment\t301'

ft_run "--all-authors takes every open pull request" "$S" list --all-authors
ft_has "pull request 9 read" "$(cat "$FT_WORK/calls.log")" "repos/o/r/issues/9/comments"

# --- seen and --new ----------------------------------------------------------------------------
(cd "$FT_WORK/repo" && PATH="$FT_WORK/bin" "$FT_TREE/tools/forgejo/$S" list --pr 7 \
  | PATH="$FT_WORK/bin" "$FT_TREE/tools/forgejo/$S" seen)
ft_run "--new hides what seen recorded" "$S" list --pr 7 --new
ft_eq "nothing new" "$FT_OUT" ""
ft_run "without --new the rows stay" "$S" list --pr 7
ft_has "still listed" "$FT_OUT" "needs a test"
ft_fixture "${P}_issues_7_comments_limit_50_page_1" '[
 {"id":104,"user":{"login":"sam"},"created_at":"2026-11-24T13:00:00Z","body":"one more"}]'
ft_run "--new shows a row that arrived later" "$S" list --pr 7 --new
ft_has "the new comment" "$FT_OUT" $'7\tcomment\t104\tsam'
ft_lacks "the old review stays hidden" "$FT_OUT" "needs a test"

ft_run "an unknown verb" "$S" bogus
ft_eq "exit 64" "$FT_RC" 64
STUB_CURL_FAIL=1 ft_run "a failed call" "$S" list --pr 7
ft_eq "exit 1 on a failed call" "$FT_RC" 1

# --- GitHub ------------------------------------------------------------------------------------
git -C "$FT_WORK/repo" remote set-url origin "https://github.com/o/r.git"
cat >"$FT_WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >>"$FT_WORK/calls.log"
path="${*: -1}"
key="$(printf '%s' "$path" | sed -E 's#[^A-Za-z0-9]+#_#g')"
[ -f "$FT_WORK/fix/gh_$key.json" ] || { echo "stub gh: no fixture $key" >&2; exit 1; }
cat "$FT_WORK/fix/gh_$key.json"
STUB
chmod +x "$FT_WORK/bin/gh"
ft_fixture gh_user '{"login":"matt"}'
ft_fixture "gh_repos_o_r_pulls_state_open_per_page_100" '[{"number":4,"user":{"login":"matt"}}]'
ft_fixture "gh_repos_o_r_issues_4_comments" '[{"id":9,"user":{"login":"sam"},"created_at":"2026-11-24T10:00:00Z","body":"hi"}]'
ft_fixture "gh_repos_o_r_pulls_4_reviews" '[{"id":8,"user":{"login":"sam"},"state":"CHANGES_REQUESTED","body":"fix it","submitted_at":"2026-11-24T10:10:00Z"}]'
ft_fixture "gh_repos_o_r_pulls_4_comments" '[{"id":7,"user":{"login":"sam"},"created_at":"2026-11-24T10:11:00Z","body":"here","path":"x.go","line":3}]'

ft_run "GitHub uses gh and never curl" "$S" list
ft_eq "exit 0" "$FT_RC" 0
ft_has "thread comment" "$FT_OUT" $'4\tcomment\t9\tsam'
ft_has "review" "$FT_OUT" $'4\treview\t8\tsam\t2026-11-24T10:10:00Z\tchanges_requested\t-\tfix it'
ft_has "inline" "$FT_OUT" $'4\tinline\t7\tsam\t2026-11-24T10:11:00Z\t-\tx.go:3\there'
ft_eq "no curl call" "$(ft_calls curl)" 0

ft_summary
