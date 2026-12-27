#!/usr/bin/env bash
# Give a consumer the restamp job with one pull request. Without --open it is a dry run: it prints
# the plan, and it writes nothing. It clones nothing in either mode.
#
# The sweep (consumers-sweep.sh --ci-gaps) names each consumer that lacks a part:
#   - .github/workflows/restamp-agent-standards.yml, or a current copy of it
#   - a workflow that checks out with `submodules: true`
#   - a workflow step that runs `check-wiring.sh --ci`
# This script reads the sweep row of one consumer. A dry run prints the steps that add the missing
# parts, the branch name, and the pull request text.
#
# With --open, it writes the workflow files to the branch fix/restamp-agent-standards through the
# Forgejo API, then opens the pull request with `vcs pr create`. It opens no second pull request:
#   - an open one from that branch stays the only one
#   - a closed one that nobody merged means a person declined, so the script opens nothing
# The hourly run uses this mode. See docs/Topics/Consumers.md.
#
# Usage: consumers-restamp-pr.sh --repo owner/name [--registry <file>] [--open]
# stdout: the plan, or with --open one line: `opened <url>`, `already open <url>`, or
#         `not opened, a person closed <url>`. Nothing when the consumer lacks no part.
# Exit 0  = one of those lines printed, or the consumer lacks nothing.
# Exit 64 = usage error.
# Exit 1  = a read or a write failed, or the token can't read the consumer.
# env:    CONSUMERS_SWEEP  the sweep script. Default: consumers-sweep.sh beside this script.
#         VCS_TOKEN        the token. --open needs write access to the consumer.
#         VCS_BIN          the vcs binary. Default: vcs.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWEEP=${CONSUMERS_SWEEP:-$HERE/consumers-sweep.sh}
TEMPLATES="$HERE/../../templates/workflows"
RENDER="$HERE/../../bin/render-workflow.sh"
HOST=${FORGEJO_HOST:-https://git.grey.ooo}
case $HOST in http://* | https://*) ;; *) HOST=https://$HOST ;; esac
repo="" registry=() open=0

die() { echo "consumers-restamp-pr: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case $1 in
    --repo) repo=${2:?--repo needs owner/name}; shift 2 ;;
    --registry) registry=(--registry "${2:?--registry needs a file}"); shift 2 ;;
    --open) open=1; shift ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "consumers-restamp-pr: unknown argument: $1" >&2; exit 64 ;;
  esac
done
[ -n "$repo" ] || { echo "consumers-restamp-pr: --repo is required" >&2; exit 64; }

rc=0
row=$("$SWEEP" --repo "$repo" --ci-gaps ${registry[@]+"${registry[@]}"} 2>/dev/null | tail -n +2) || rc=$?
# Exit 1 with a row is a gap. Exit 1 with no row is a failed call.
if [ -z "$row" ]; then
  [ "$rc" -eq 0 ] || die "the sweep failed for $repo"
  echo "consumers-restamp-pr: $repo lacks no part. No pull request needed." >&2
  exit 0
fi
[ "$(cut -f9 <<<"$row")" != unreadable ] || die "can't read $repo. Use a token that has access to it."

restamp=$(cut -f7 <<<"$row")
ci=$(cut -f8 <<<"$row")
branch=fix/restamp-agent-standards
title="Add the agent-standards restamp job"
name=${repo##*/}

files=() parts=()
case $restamp in
  missing | stale)
    files+=(restamp-agent-standards.yml)
    if [ "$restamp" = missing ]; then verb=add; else verb=refresh; fi
    parts+=("$verb .github/workflows/restamp-agent-standards.yml")
    ;;
esac
case $ci in
  ok | n/a) ;;
  *)
    files+=(check-agent-standards-wiring.yml)
    parts+=("add .github/workflows/check-agent-standards-wiring.yml, which checks out with submodules: true and runs check-wiring.sh --ci")
    ;;
esac

# body <file>...: the pull request text.
body() {
  cat <<'BODY'
The hourly check of agent-standards found that this repository lacks a part of the restamp setup. A pin bump then leaves the install stamp behind, and the next pull request fails.

This change writes these CI files:

BODY
  # shellcheck disable=SC2016  # the backticks are Markdown
  printf -- '- `.github/workflows/%s`\n' "$@"
  cat <<'BODY'

Before you merge:

- Add this repository to `local.restamp_repos` in `keys/restamp.tf` of Grey.ooo/Infrastructure. Tofu then writes the secret RESTAMP_TOKEN, so CI runs on the restamp commit.
- When the wiring check reports a fault, run `.claude/agent-standards/bin/install.sh` on this branch. Then commit `.claude/`.

To decline, close this pull request. The hourly run does not open a second one.
BODY
}

if [ "$open" -eq 0 ]; then
  echo "# Dry run for $repo. Nothing was cloned or opened."
  echo "# sweep row: restamp=$restamp ci=$ci"
  echo "# The pull request will:"
  printf '#   - %s\n' "${parts[@]}"
  cat <<PLAN

git clone --recurse-submodules $HOST/$repo.git "\$(mktemp -d)/$name" && cd "\$_"
vcs git branch create $branch
.claude/agent-standards/bin/install.sh        # copies the missing workflow templates
.claude/agent-standards/bin/install.sh --check
vcs git commit -m "$title"
vcs git push
vcs pr create "$title" --head $branch --body-file <body>

# PR body:
PLAN
  body "${files[@]}" | sed 's/^/#   /'
  exit 0
fi

# api <path>: print the response body. A non-2xx answer is a failed call.
# send <method> <path> <json>: one write.
auth=(--netrc)
[ -z "${VCS_TOKEN:-}" ] || auth=(-H "Authorization: token $VCS_TOKEN")
api() { curl -fsS "${auth[@]}" "$HOST/api/v1$1" 2>/dev/null; }
send() { curl -fsS "${auth[@]}" -X "$1" -H 'Content-Type: application/json' -d "$3" "$HOST/api/v1$2"; }

default=$(api "/repos/$repo" | jq -r .default_branch) || die "can't read $repo"

# Every pull request that ever came from the branch. A deleted head branch leaves its name in
# `label` only. A failed list must stop here, or a declined pull request opens again.
found="" page=1
while [ "$page" -le 40 ]; do
  chunk=$(api "/repos/$repo/pulls?state=all&limit=50&page=$page") || die "can't list the pull requests of $repo"
  [ "$(jq length <<<"$chunk")" -gt 0 ] || break
  found+=$(jq -c --arg b "$branch" --arg r "$repo" \
    '.[] | select((.head.ref == $b or .head.label == $b) and (.head.repo.full_name // $r) == $r)' <<<"$chunk")$'\n'
  page=$((page + 1))
done
url=$(jq -rs 'map(select(.state == "open")) | .[0].html_url // empty' <<<"$found")
[ -z "$url" ] || { echo "already open $url"; exit 0; }
url=$(jq -rs 'sort_by(.number) | last | select(. != null and (.merged | not)) | .html_url' <<<"$found")
[ -z "$url" ] || { echo "not opened, a person closed $url"; exit 0; }

actions_url=$(api "/repos/$repo/raw/.claude/actions-url?ref=$default" | grep -v -E '^[[:space:]]*(#|$)' | head -n 1 | tr -d '[:space:]' || true)

# A branch with no pull request is what a failed run left. Write on top of it.
source=$default create=true
if api "/repos/$repo/branches/$branch" >/dev/null; then source=$branch create=false; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for file in "${files[@]}"; do
  path=.github/workflows/$file
  "$RENDER" "$TEMPLATES/$file" "$actions_url" >"$work/$file" 2>/dev/null || cp "$TEMPLATES/$file" "$work/$file"
  method=POST sha=""
  if old=$(api "/repos/$repo/contents/$path?ref=$source"); then
    [ "$(jq -r .content <<<"$old" | base64 -d)" != "$(cat "$work/$file")" ] || continue
    method=PUT sha=$(jq -r .sha <<<"$old")
  fi
  data=$(jq -nc --arg message "$title" --arg content "$(base64 <"$work/$file" | tr -d '\n')" \
    --arg sha "$sha" --arg from "$default" --arg to "$branch" --argjson create "$create" \
    '{message: $message, content: $content}
     + (if $create then {branch: $from, new_branch: $to} else {branch: $to} end)
     + (if $sha == "" then {} else {sha: $sha} end)')
  send "$method" "/repos/$repo/contents/$path" "$data" >/dev/null ||
    die "can't write $path in $repo. Does the token have write access to it?"
  create=false source=$branch
done
[ "$create" = false ] || die "$repo already holds every file, so there is nothing to open"

body "${files[@]}" >"$work/body.md"
out=$("${VCS_BIN:-vcs}" pr create "$title" --repo "$repo" --host "${HOST#*://}" \
  --head "$branch" --base "$default" --body-file "$work/body.md") || die "can't open the pull request in $repo"
echo "opened $(head -n 1 <<<"$out" | cut -f2)"
