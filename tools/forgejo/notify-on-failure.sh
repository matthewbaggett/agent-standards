#!/usr/bin/env bash
# Canonical copy: agent-standards/tools/forgejo/notify-on-failure.sh. A workflow calls it through
# the composite action at agent-standards/actions/notify-on-failure. See
# agent-standards/docs/Topics/Workflow-Failure-Issues.md.
#
# Report a workflow's result to the repo's issue tracker, so a failed unattended run is seen.
#
# Why: a failed scheduled run on this Forgejo notifies nobody. Only the Actions tab shows it.
# stuff.grey.ooo's nightly security sweep failed for six weeks before anyone looked.
#
#   failure            open an issue, or add a comment to the one that is open already
#   success            close the open issue, with a comment that links the passing run
#   cancelled, skipped do nothing
#
# One workflow has at most one open issue. The script finds it by its label and its exact title.
# Don't rename the issue, and don't remove the label, or the next failure opens a second one.
#
# Environment:
#   NOTIFY_TOKEN     token with issue write on the repo. Falls back to GITHUB_TOKEN. Never an argument.
#   GITHUB_SERVER_URL, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_NUMBER, GITHUB_SHA,
#   GITHUB_WORKFLOW  set by the runner. --repo and --key override the last one and GITHUB_REPOSITORY.
#
# Usage: notify-on-failure.sh --result <success|failure|cancelled|skipped> [--summary-file path] [--key name] [--label name] [--repo owner/name]
# Exit 0  = the tracker matches the result, or there was nothing to do.
# Exit 1  = an API call failed.
# Exit 64 = usage error.

set -euo pipefail

curl="${CURL:-curl}"
result=""
summary_file=""
key="${GITHUB_WORKFLOW:-}"
label="ci-failure"
repo="${GITHUB_REPOSITORY:-}"
server="${GITHUB_SERVER_URL:-}"
token="${NOTIFY_TOKEN:-${GITHUB_TOKEN:-}}"
# Forgejo refuses a longer body. Keep the summary well under that.
max_summary=30000

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit 64
}

while [ $# -gt 0 ]; do
  case "$1" in
    --result) result="${2:?}"; shift 2 ;;
    --summary-file) summary_file="${2:?}"; shift 2 ;;
    --key) key="${2:?}"; shift 2 ;;
    --label) label="${2:?}"; shift 2 ;;
    --repo) repo="${2:?}"; shift 2 ;;
    *) usage ;;
  esac
done
case "$result" in success | failure | cancelled | skipped) ;; *) usage ;; esac
[ -n "$key" ] && [ -n "$repo" ] && [ -n "$server" ] || usage

case "$result" in
  cancelled | skipped)
    echo "notify-on-failure: result is $result. Nothing to report."
    exit 0 ;;
esac

if [ -z "$token" ]; then
  echo "notify-on-failure: set NOTIFY_TOKEN or GITHUB_TOKEN" >&2
  exit 64
fi

title="Workflow failing: $key"
api_base="${server%/}/api/v1/repos/$repo"

# api METHOD PATH [JSON]. Prints the response body. curl reads the token header as config on
# stdin, so the token never shows in the process list or in a URL.
api() {
  local method="$1" path="$2" data="${3:-}" out status
  local args=(-sS -X "$method" --config - -H 'Accept: application/json' -w '\n%{http_code}')
  [ -z "$data" ] || args+=(-H 'Content-Type: application/json' --data-binary "$data")
  out="$("$curl" "${args[@]}" "$api_base/$path" <<<"header = \"Authorization: token $token\"")"
  status="${out##*$'\n'}"
  out="${out%$'\n'*}"
  if [[ ! "$status" =~ ^2 ]]; then
    echo "notify-on-failure: $method $path returned HTTP $status" >&2
    echo "$out" >&2
    exit 1
  fi
  printf '%s' "$out"
}

# The run's own html_url is the web address. The address takes the run's index, not its id,
# so build it by hand only when the API can't answer.
run_url="${server%/}/$repo/actions/runs/${GITHUB_RUN_NUMBER:-${GITHUB_RUN_ID:-}}"
if [ -n "${GITHUB_RUN_ID:-}" ]; then
  url="$( (api GET "actions/runs/$GITHUB_RUN_ID" 2>/dev/null || true) | jq -r '.html_url // empty' 2>/dev/null || true)"
  [ -z "$url" ] || run_url="$url"
fi
sha="${GITHUB_SHA:-unknown}"
commit_url="${server%/}/$repo/commit/$sha"

# The open issue for this key, or empty.
labels_q="$(jq -rn --arg l "$label" '$l | @uri')"
issue="$(api GET "issues?state=open&type=issues&labels=$labels_q&limit=50" \
  | jq -r --arg t "$title" '[.[] | select(.title == $t)] | sort_by(.number) | first | .number // empty')"

report() {
  local verb="$1" summary=""
  # A passing run's summary file can still hold text, such as findings under the threshold.
  # Leave it out, or the closing comment reads like a failure.
  if [ "$result" = failure ] && [ -n "$summary_file" ] && [ -s "$summary_file" ]; then
    summary="$(head -c "$max_summary" "$summary_file")"
    [ "$(wc -c < "$summary_file")" -le "$max_summary" ] || summary+=$'\n[cut: the run log holds the rest]'
  fi
  # shellcheck disable=SC2016 # The backticks are Markdown, not command substitution.
  printf '**Workflow `%s` %s.**\n\n| | |\n|---|---|\n| Run | %s |\n| Commit | [`%s`](%s) |\n' \
    "$key" "$verb" "$run_url" "${sha:0:10}" "$commit_url"
  # shellcheck disable=SC2016 # The backticks are Markdown, not command substitution.
  [ -z "$summary" ] || printf '\n<details open><summary>Summary</summary>\n\n```text\n%s\n```\n\n</details>\n' "$summary"
}

comment() {
  api POST "issues/$1/comments" "$(jq -n --arg b "$2" '{body: $b}')" >/dev/null
}

if [ "$result" = "success" ]; then
  if [ -z "$issue" ]; then
    echo "notify-on-failure: no open issue for \"$key\". Nothing to close."
    exit 0
  fi
  comment "$issue" "$(report "passed")"
  api PATCH "issues/$issue" '{"state":"closed"}' >/dev/null
  echo "notify-on-failure: closed #$issue"
  exit 0
fi

if [ -n "$issue" ]; then
  comment "$issue" "$(report "failed again")"
  echo "notify-on-failure: added a comment to #$issue"
  exit 0
fi

label_id=""
page=1
while [ -z "$label_id" ]; do
  labels="$(api GET "labels?limit=50&page=$page")"
  [ "$(jq 'length' <<<"$labels")" -gt 0 ] || break
  label_id="$(jq -r --arg l "$label" '.[] | select(.name == $l) | .id' <<<"$labels" | head -n1)"
  page=$((page + 1))
done
if [ -z "$label_id" ]; then
  label_id="$(api POST labels "$(jq -n --arg l "$label" \
    '{name: $l, color: "#d73a4a", description: "A scheduled or unattended workflow is failing"}')" | jq -r '.id')"
fi
body="$(report "failed")"$'\n\nThis issue closes by itself when the workflow next passes.'
issue="$(api POST issues "$(jq -n --arg t "$title" --arg b "$body" --argjson l "$label_id" \
  '{title: $t, body: $b, labels: [$l]}')" | jq -r '.number')"
echo "notify-on-failure: opened #$issue"
