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
#   clear   Deletes the flag, because the text passes now.
#
# The marker names the target: the PR body, or one comment by its id. Each target gets its own
# flag. The workflow skips any comment that holds the marker, so a flag never lints itself.
#
# Usage: scripts/tracker-prose-flag.sh upsert <target> <body-file>
#        scripts/tracker-prose-flag.sh clear  <target>
# <target> is "pr" or "comment-<id>".
# Env: FORGEJO_TOKEN, API_URL (…/api/v1/repos/<owner>/<repo>), ISSUE_NUMBER.

set -euo pipefail

mode="${1:?usage: tracker-prose-flag.sh upsert|clear <target> [body-file]}"
target="${2:?missing target}"
: "${FORGEJO_TOKEN:?}" "${API_URL:?}" "${ISSUE_NUMBER:?}"

marker="<!-- lint-tracker-prose:${target} -->"

api() {
  curl -sSf -H "Authorization: token ${FORGEJO_TOKEN}" -H "Content-Type: application/json" "$@"
}

# The ids of every flag comment for this target, oldest first. Reads each page of comments.
flag_ids() {
  local page=1 batch
  while :; do
    batch=$(api "${API_URL}/issues/${ISSUE_NUMBER}/comments?limit=50&page=${page}")
    [ "$(jq 'length' <<<"$batch")" -gt 0 ] || break
    jq -r --arg m "$marker" '.[] | select(.body | contains($m)) | .id' <<<"$batch"
    page=$((page + 1))
  done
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
