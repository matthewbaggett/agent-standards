#!/usr/bin/env bash
# List the feedback that people gave on open pull requests, on Forgejo or on GitHub.
#
# Answers: has anyone commented on, reviewed, or asked for changes on a pull request that I own,
# and have I already seen it? See docs/Topics/Forgejo-Scripts.md.
#
# The forge comes from the `origin` remote. `github.com` uses `gh api`. Any other host is a Forgejo
# or Gitea host, and uses `curl` with `--netrc`, or with the token in $VCS_TOKEN or $FORGEJO_TOKEN.
#
# Output of `list`, tab-separated, no header, oldest first within each pull request:
#   pr        the pull request index.
#   kind      comment (a thread comment), review (a review with a body), or inline (a comment on a
#             line of the diff).
#   id        the id of the comment or the review. Ids of two kinds can match, so the pair kind and
#             id is the key.
#   user      the login of the author.
#   created   the time, such as 2026-11-24T10:00:00Z.
#   state     for a review: approved, changes_requested, or commented. Otherwise `-`.
#   location  for an inline comment: path:line. Otherwise `-`.
#   body      the text on one line. A newline in it is the two characters \n. A tab is the two
#             characters \t.
#
# Own text is not feedback, and a default run leaves it out: a comment by the signed-in user, a claim
# line, a patrol park line, and a line that starts with `feedback-fetcher:`. `--include-self` keeps
# them.
#
# Which pull requests: `--pr <n>` names one, and it can repeat. Without it, the script reads every
# open pull request that the signed-in user wrote, is assigned to, or was asked to review.
# `--author <login>` swaps the writer test for another login. `--all-authors` takes every open pull
# request.
#
# Memory: `list --new` hides each row that `seen` recorded. `seen` reads rows of `list` on stdin and
# records each one in `feedback-seen.tsv` of the git common directory, so every worktree of a
# checkout shares one record. It records nothing for a row that is already there.
#
# Usage: vcs-feedback.sh list [--pr <n>]... [--author <login>|--all-authors] [--new]
#                             [--include-self] [--repo owner/name]
#        vcs-feedback.sh seen [--repo owner/name] < rows
# Exit 0  = done. An empty list is not an error.
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = a needed tool is missing: curl or gh, and jq.

set -euo pipefail

die() {
  local code="$1"
  shift
  echo "vcs-feedback.sh: $*" >&2
  exit "$code"
}

usage() {
  sed -n '/^# Usage:/,/^# Exit 0/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' | head -n 4 >&2
  exit 64
}

VERB="${1:-}"
[ -n "$VERB" ] || usage
shift
case "$VERB" in list | seen) ;; *) usage ;; esac

PRS=() AUTHOR="" ALL=0 NEW=0 SELF=0 REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --pr) [ $# -ge 2 ] || usage; PRS+=("$2"); shift 2 ;;
    --author) [ $# -ge 2 ] || usage; AUTHOR="$2"; shift 2 ;;
    --all-authors) ALL=1; shift ;;
    --new) NEW=1; shift ;;
    --include-self) SELF=1; shift ;;
    --repo) [ $# -ge 2 ] || usage; REPO="$2"; shift 2 ;;
    *) usage ;;
  esac
done

command -v jq >/dev/null 2>&1 || die 69 "jq is missing"

origin="$(git remote get-url origin 2>/dev/null || true)"
[ -n "$origin" ] || die 64 "no origin remote here"
# host and owner/name from https://host/o/r.git, ssh://git@host/o/r.git, or git@host:o/r.git
rest="${origin%.git}"
rest="${rest%/}"
rest="${rest#*://}"
rest="${rest#*@}"
HOST="${rest%%[:/]*}"
SLUG="${rest#*[:/]}"
[ -n "$REPO" ] || REPO="$SLUG"

if [ "$HOST" = github.com ]; then
  FORGE=github
  command -v gh >/dev/null 2>&1 || die 69 "gh is missing, and origin is GitHub"
else
  FORGE=forgejo
  command -v curl >/dev/null 2>&1 || die 69 "curl is missing"
fi

COMMON="$(git rev-parse --git-common-dir 2>/dev/null || true)"
[ -n "$COMMON" ] || die 64 "not in a git checkout"
SEEN="$COMMON/feedback-seen.tsv"

# get <path>: print the JSON of an API path, with every page joined into one array. A path that
# answers one object prints that object.
get() {
  local path="$1" page=1 out="" chunk n sep
  if [ "$FORGE" = github ]; then
    gh api --paginate "$path" 2>/dev/null | jq -s 'if length == 1 then .[0] else add end' \
      || die 1 "gh api failed for $path"
    return 0
  fi
  case "$path" in *\?*) sep="&" ;; *) sep="?" ;; esac
  local auth=(--netrc)
  [ -z "${VCS_TOKEN:-${FORGEJO_TOKEN:-}}" ] || auth=(-H "Authorization: token ${VCS_TOKEN:-$FORGEJO_TOKEN}")
  while :; do
    # /user answers one object, so it takes no page parameters.
    if [ "$path" = user ]; then
      chunk="$(curl -fsS "${auth[@]}" "https://$HOST/api/v1/user" 2>/dev/null)" \
        || die 1 "the call failed for $path"
    else
      chunk="$(curl -fsS "${auth[@]}" "https://$HOST/api/v1/${path}${sep}limit=50&page=$page" 2>/dev/null)" \
        || die 1 "the call failed for $path"
    fi
    # An object, such as /user, has no pages.
    if [ "$(jq -r 'type' <<<"$chunk")" != array ]; then
      printf '%s\n' "$chunk"
      return 0
    fi
    out="$(jq -s 'add' <(printf '%s' "${out:-[]}") <(printf '%s' "$chunk"))"
    n="$(jq 'length' <<<"$chunk")"
    [ "$n" -ge 50 ] || break
    page=$((page + 1))
  done
  printf '%s\n' "${out:-[]}"
}

# me: the login of the signed-in user.
me() {
  get "user" | jq -r '.login // empty'
}

if [ "$VERB" = seen ]; then
  : >>"$SEEN"
  while IFS=$'\t' read -r pr kind id _rest; do
    [ -n "${id:-}" ] || continue
    key="$REPO	$pr	$kind	$id"
    grep -qxF -- "$key" "$SEEN" || printf '%s\n' "$key" >>"$SEEN"
  done
  exit 0
fi

LOGIN="$(me)"

# The pull requests in scope.
if [ "${#PRS[@]}" -eq 0 ]; then
  who="${AUTHOR:-$LOGIN}"
  [ "$ALL" -eq 1 ] || [ -n "$who" ] || die 1 "cannot tell who is signed in. Pass --author or --pr"
  # Forgejo names a branch reviewer in requested_reviewers. GitHub names it in requested_reviewers
  # too. Both name an assignee in assignees.
  while IFS= read -r n; do
    [ -n "$n" ] && PRS+=("$n")
  done < <(get "repos/$REPO/pulls?state=open$([ "$FORGE" = github ] && echo '&per_page=100')" \
    | jq -r --arg who "$who" --argjson all "$ALL" '
        .[] | select($all == 1
          or (.user.login == $who)
          or ([.assignees[]?.login] | index($who))
          or ([.requested_reviewers[]?.login] | index($who)))
        | .number')
fi

# rows_for <pr>: print the rows of one pull request, before the own-text and seen filters.
rows_for() {
  local pr="$1"
  # thread comments
  get "repos/$REPO/issues/$pr/comments" | jq -r --arg pr "$pr" '
    .[] | [$pr, "comment", (.id|tostring), (.user.login // "-"), (.created_at // "-"), "-", "-", (.body // "")] | @tsv'
  # reviews with a body, and reviews that ask for changes
  get "repos/$REPO/pulls/$pr/reviews" | jq -r --arg pr "$pr" '
    .[]
    | select((.state // "") | ascii_upcase | . != "PENDING")
    | ((.state // "") | ascii_downcase | if . == "request_changes" then "changes_requested" else . end) as $s
    | select((.body // "") != "" or $s == "changes_requested" or $s == "approved")
    | [$pr, "review", (.id|tostring), (.user.login // "-"), (.submitted_at // .created_at // "-"),
       (if $s == "comment" then "commented" else $s end), "-", (.body // "")] | @tsv' \
    | tr -d '\r'
  # inline comments
  if [ "$FORGE" = github ]; then
    get "repos/$REPO/pulls/$pr/comments" | jq -r --arg pr "$pr" '
      .[] | [$pr, "inline", (.id|tostring), (.user.login // "-"), (.created_at // "-"), "-",
             ((.path // "-") + ":" + ((.line // .original_line // 0) | tostring)), (.body // "")] | @tsv'
  else
    local ids id
    ids="$(get "repos/$REPO/pulls/$pr/reviews" | jq -r '.[] | select((.comments_count // 0) > 0) | .id')"
    for id in $ids; do
      get "repos/$REPO/pulls/$pr/reviews/$id/comments" | jq -r --arg pr "$pr" '
        .[] | [$pr, "inline", (.id|tostring), (.user.login // "-"), (.created_at // "-"), "-",
               ((.path // "-") + ":" + ((.position // .line // 0) | tostring)), (.body // "")] | @tsv'
    done
  fi
}

for pr in ${PRS[@]+"${PRS[@]}"}; do
  rows_for "$pr" | while IFS=$'\t' read -r p kind id user created state loc body; do
    # a newline in a body is already the two characters \n only if jq escaped it. @tsv does.
    if [ "$SELF" -eq 0 ]; then
      [ "$user" != "$LOGIN" ] || continue
      case "$body" in
        "⏳ claim "* | "patrol: parked"* | "feedback-fetcher:"*) continue ;;
      esac
    fi
    if [ "$NEW" -eq 1 ] && [ -f "$SEEN" ] \
      && grep -qxF -- "$REPO	$p	$kind	$id" "$SEEN"; then
      continue
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$p" "$kind" "$id" "$user" "$created" "$state" "$loc" "$body"
  done
done
