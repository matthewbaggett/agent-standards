#!/usr/bin/env bash
# Keep one flag comment for each linted text, not one for each lint run.
#
# lint-tracker-prose.yml lints a PR body or a comment each time it changes. It used to post a
# new flag comment on every failed run, so each edit of a PR body added one more comment. This
# script finds the flag that belongs to the linted text by a hidden marker line, and then:
#
#   upsert  Edits that flag to hold the new findings, or posts it if there's none. It doesn't
#           edit a flag whose text is already the same. It deletes a duplicate flag, which a
#           race between two runs can leave.
#   clear   Deletes the flag, because the text passes now, or because the text is a claim line
#           that the workflow no longer lints.
#   prune   Deletes each flag on the issue whose target comment no longer exists. It takes no
#           target.
#
# The marker names the target: the PR body, or one comment by its id. Each target gets its own
# flag. The workflow skips any comment that holds the marker, so a flag never lints itself.
#
# Why prune exists: Forgejo sends no event when someone deletes a comment, so no run starts
# then. The flag for that comment stays. Each later run on the same issue calls prune. prune
# reads the issue's comment list once. A flag whose "comment-<id>" target isn't in that list
# points at a deleted comment, so prune deletes it. The flag for the PR body is never pruned.
#
# Usage: scripts/tracker-prose-flag.sh upsert <target> <body-file>
#        scripts/tracker-prose-flag.sh clear  <target>
#        scripts/tracker-prose-flag.sh prune
# <target> is "pr" or "comment-<id>".
# Env: FORGEJO_TOKEN, API_URL (…/api/v1/repos/<owner>/<repo>), ISSUE_NUMBER.

set -euo pipefail

mode="${1:?usage: tracker-prose-flag.sh upsert|clear <target> [body-file] | prune}"
: "${FORGEJO_TOKEN:?}" "${API_URL:?}" "${ISSUE_NUMBER:?}"

api() {
  curl -sSf -H "Authorization: token ${FORGEJO_TOKEN}" -H "Content-Type: application/json" "$@"
}

if [ "$mode" = prune ]; then
  # Each line: "<flag id> <target comment id>", for each flag whose target comment no longer exists.
  api "${API_URL}/issues/${ISSUE_NUMBER}/comments" |
    jq -r '
      [.[].id | tostring] as $live
      | .[]
      | (.body | capture("<!-- lint-tracker-prose:comment-(?<t>[0-9]+) -->")?) as $m
      | select($m != null and ($live | index($m.t) | not))
      | "\(.id) \($m.t)"' |
    while read -r flag target_id; do
      api -X DELETE "${API_URL}/issues/comments/${flag}" >/dev/null
      echo "tracker-prose-flag: deleted flag ${flag}. Comment ${target_id} no longer exists."
    done
  exit 0
fi

target="${2:?missing target}"

marker="<!-- lint-tracker-prose:${target} -->"

# The ids of every flag comment for this target, oldest first. Forgejo's issue comments
# endpoint returns all comments in one response. It ignores `page` and `limit`, so a page loop
# never ends.
flag_ids() {
  api "${API_URL}/issues/${ISSUE_NUMBER}/comments" |
    jq -r --arg m "$marker" '.[] | select(.body | contains($m)) | .id'
}

mapfile -t ids < <(flag_ids)

case "$mode" in
  upsert)
    body_file="${3:?missing body-file}"
    body=$(printf '%s\n\n%s' "$marker" "$(cat "$body_file")")
    payload=$(jq -n --arg b "$body" '{body: $b}')
    if [ "${#ids[@]}" -eq 0 ]; then
      api -X POST -d "$payload" "${API_URL}/issues/${ISSUE_NUMBER}/comments" >/dev/null
      echo "tracker-prose-flag: posted a flag for ${target}."
      exit 0
    fi
    current=$(api "${API_URL}/issues/comments/${ids[0]}" | jq -r '.body')
    if [ "$current" = "$body" ]; then
      echo "tracker-prose-flag: flag ${ids[0]} for ${target} already holds these findings."
    else
      api -X PATCH -d "$payload" "${API_URL}/issues/comments/${ids[0]}" >/dev/null
      echo "tracker-prose-flag: updated flag ${ids[0]} for ${target}."
    fi
    for id in "${ids[@]:1}"; do
      api -X DELETE "${API_URL}/issues/comments/${id}" >/dev/null
      echo "tracker-prose-flag: deleted duplicate flag ${id}."
    done
    ;;
  clear)
    for id in "${ids[@]}"; do
      api -X DELETE "${API_URL}/issues/comments/${id}" >/dev/null
      echo "tracker-prose-flag: deleted flag ${id}. ${target} passes now."
    done
    ;;
  *)
    echo "tracker-prose-flag: unknown mode '${mode}'" >&2
    exit 2
    ;;
esac
