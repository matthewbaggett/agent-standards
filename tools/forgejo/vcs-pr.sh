#!/usr/bin/env bash
# Write to one pull request: create, edit, ready, draft, close, merge, comment, or rebase.
#
# Answers: how do I change a pull request without naming a tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   create    index, url
#   comment   comment-id, url
#   edit      ok
#   ready     ok
#   draft     ok
#   close     ok
#   merge     ok
#   rebase    ok, or `already` when the box has a tick
#
# Text always comes from a file, never from the command line. The script lints the title and the
# body before any tool runs. A finding, or a linter that can't run, sends nothing (exit 65 or 69).
# A draft is a title that starts with `WIP: `. `fj` has no draft flag. `tea` has `--draft`, but
# the script writes the prefix itself for every tool, so a draft looks the same whatever tool
# made it.
#
# Tools, tried in this order for each verb. A tool must cover the whole call:
#   create   fj, tea, curl
#   edit     fj, tea, curl when only --title is set. tea, curl when --body-file or --base is set.
#            `fj pr edit body` takes the text on the command line, not from a file.
#            `fj pr edit` has no base verb
#   ready    tea, curl. The call reads the title first. `fj` has no raw read of one title
#   draft    tea, curl. The same reason
#   close    fj, tea, curl
#   merge    fj, tea, curl
#   comment  tea, curl. `fj pr comment` prints no comment id
#   rebase   tea, curl. The call reads the body first
# `tea` and `curl` here mean the raw API, with the login of `tea` or `~/.netrc`. `fj` can act
# only on the repo of the origin remote, so --repo for another repo skips `fj`.
# FORGEJO_TOOL=fj|tea|curl forces one tool. The script prints `forgejo: tool=<x>` on stderr.
# A write makes one attempt. It never falls back to another tool after a failure.
# A failed merge prints the message of the server on stderr. When the head commit is already on
# the base branch, it says so, because the server refuses a merge with nothing to merge.
#
# Every body that `create`, `edit`, and `comment` send gets a hidden trace line at the end
# (forgejo_trace_stamp in forgejo-lib.sh). `--trace <skill>[:<step>]` fills the skill and the
# step. `$FORGEJO_TRACE` is the fallback. An exact claim line gets no trace line.
#
# `rebase` ticks the rebase box of a Renovate pull request: the line that holds
# `<!-- rebase-check -->`. Renovate then rebases the branch and pushes, so CI runs again. The
# Forgejo API has no call that runs a job again, so this is the way to rerun the CI of a bot PR.
# The body is the bot's text, so `rebase` lints nothing and adds no trace line. It changes only
# `[ ]` to `[x]` on that one line. A body with no such line is an error.
#
# Usage: forgejo-pr.sh create <title> --body-file <file> [--base <branch>] [--head <branch>] [--draft] [--repo owner/name]
#        forgejo-pr.sh edit <n> [--title <title>] [--body-file <file>] [--base <branch>] [--repo owner/name]
#        forgejo-pr.sh ready <n> [--repo owner/name]
#        forgejo-pr.sh draft <n> [--repo owner/name]
#        forgejo-pr.sh close <n> [--repo owner/name]
#        forgejo-pr.sh merge <n> [--method merge|rebase|rebase-merge|squash] [--delete-branch] [--repo owner/name]
#        forgejo-pr.sh comment <n> --body-file <file> [--repo owner/name]
#        forgejo-pr.sh rebase <n> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the pull request is not found.
# Exit 64 = usage error.
# Exit 65 = the prose lint found a problem.
# Exit 69 = no usable tool, or the linter can't run.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  create | edit | ready | draft | close | merge | comment | rebase) ;;
  *) usage ;;
esac

n=""
title=""
have_title=0
body_file=""
repo=""
trace="${FORGEJO_TRACE:-}"
base_branch=""
head_branch=""
draft=0
method=""
delete_branch=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:?}"; shift 2 ;;
    --trace) trace="${2:?}"; shift 2 ;;
    --body-file) [ "$verb" = create ] || [ "$verb" = edit ] || [ "$verb" = comment ] || usage; body_file="${2:?}"; shift 2 ;;
    --title) [ "$verb" = edit ] || usage; title="${2:?}"; have_title=1; shift 2 ;;
    --base) [ "$verb" = create ] || [ "$verb" = edit ] || usage; base_branch="${2:?}"; shift 2 ;;
    --head) [ "$verb" = create ] || usage; head_branch="${2:?}"; shift 2 ;;
    --draft) [ "$verb" = create ] || usage; draft=1; shift ;;
    --method) [ "$verb" = merge ] || usage; method="${2:?}"; shift 2 ;;
    --delete-branch) [ "$verb" = merge ] || usage; delete_branch=1; shift ;;
    -*) usage ;;
    *)
      if [ "$verb" = create ] && [ -z "$title" ] && [ "$have_title" -eq 0 ]; then
        title="$1"; have_title=1
      elif [ "$verb" != create ] && [ -z "$n" ]; then
        n="$1"
      else
        usage
      fi
      shift
      ;;
  esac
done

case "$verb" in
  create)
    [ "$have_title" -eq 1 ] && [ -n "$title" ] && [ -n "$body_file" ] || usage
    ;;
  comment)
    [[ "$n" =~ ^[0-9]+$ ]] && [ -n "$body_file" ] || usage
    ;;
  edit)
    [[ "$n" =~ ^[0-9]+$ ]] || usage
    [ "$have_title" -eq 1 ] || [ -n "$body_file" ] || [ -n "$base_branch" ] || usage
    [ "$have_title" -eq 0 ] || [ -n "$title" ] || usage
    ;;
  merge)
    [[ "$n" =~ ^[0-9]+$ ]] || usage
    method="${method:-merge}"
    case "$method" in merge | rebase | rebase-merge | squash) ;; *) usage ;; esac
    ;;
  ready | draft | close | rebase)
    [[ "$n" =~ ^[0-9]+$ ]] || usage
    ;;
esac
case "$title" in *$'\n'*) forgejo_die "$FORGEJO_EX_USAGE" "a title must have one line" ;; esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Lint what we send, before any tool runs. Read the body once, lint that copy, and send that same
# copy. A change to the original file after this point can't reach the tracker. No flag or
# variable turns the lint off. A comment that is one exact claim line skips it (forgejo_lint_comment).
if [ -n "$body_file" ]; then
  forgejo_stage_body "$body_file" "$tmp/body.txt"
  body_file="$tmp/body.txt"
  if [ "$verb" = comment ]; then
    forgejo_lint_comment "$body_file"
  else
    forgejo_lint_file "$body_file" body
  fi
  forgejo_trace_stamp "$body_file" "$trace"
fi
[ "$have_title" -eq 0 ] || forgejo_lint_title "$tmp" "$title" pr-title

forgejo_resolve_repo "$repo"

fj_tools=""
[ "$FORGEJO_REPO_IS_ORIGIN" -eq 1 ] && fj_tools="fj"

# Pick the tool for the verb.
case "$verb" in
  comment | ready | draft | rebase) forgejo_pick tea curl ;;
  edit)
    if [ -n "$body_file" ] || [ -n "$base_branch" ]; then forgejo_pick tea curl; else forgejo_pick $fj_tools tea curl; fi
    ;;
  *) forgejo_pick $fj_tools tea curl ;;
esac
tool="$FORGEJO_PICKED"

base="https://$FORGEJO_HOST/$FORGEJO_REPO"

# merge_fail <tool> <server text>: end a failed merge with the reason. Print what the server said.
# Then read the pull request, and say so when its head commit is already on the base branch.
# A merge of such a pull request has nothing to merge, and the server refuses it.
merge_fail() {
  local who="$1" said="$2" info merged base_ref head_sha merge_base
  echo "forgejo: $who failed on merge of pull request $n" >&2
  if [ -n "$said" ]; then
    echo "forgejo: the server said: $said" >&2
  else
    echo "forgejo: the server gave no reason" >&2
  fi
  info="$(unset FORGEJO_ERR_FILE FORGEJO_TOOL; forgejo_api "repos/$FORGEJO_REPO/pulls/$n" 2>/dev/null && printf '%s' "$FORGEJO_BODY")" || info=""
  if jq -e 'type == "object" and has("number")' <<<"$info" >/dev/null 2>&1; then
    merged="$(jq -r '.merged // false' <<<"$info")"
    base_ref="$(jq -r '.base.ref // "the base branch"' <<<"$info")"
    head_sha="$(jq -r '.head.sha // ""' <<<"$info")"
    merge_base="$(jq -r '.merge_base // ""' <<<"$info")"
    if [ "$merged" = true ]; then
      echo "forgejo: pull request $n is already merged" >&2
    elif [ -n "$head_sha" ] && [ "$head_sha" = "$merge_base" ]; then
      echo "forgejo: the head commit ${head_sha:0:10} is already on $base_ref, so there is nothing to merge. Close pull request $n" >&2
    fi
  fi
  exit "$FORGEJO_EX_FAIL"
}

# fj_run <args>: run fj. A failure, or an error line, is a failure.
fj_run() {
  local out rc=0
  out="$(fj "$@" 2>&1)" || rc=$?
  out="$(forgejo_clean <<<"$out")"
  if [ "$rc" -ne 0 ] || grep -qiE "doesn't exist|does not exist|not found|^error" <<<"$out"; then
    FORGEJO_USED=fj
    if [ "$verb" = merge ]; then
      merge_fail "fj" "$(tr '\n' ' ' <<<"$out")"
    fi
    forgejo_die "$FORGEJO_EX_FAIL" "fj failed: $(head -n1 <<<"$out")"
  fi
  FORGEJO_BODY="$out"
  FORGEJO_USED=fj
}

# need_pr: the body of a write holds a pull request object.
need_pr() {
  jq -e 'type == "object" and has("number")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the pull request"
}

# read_title: print the title of the pull request, read with the picked tool only.
read_title() {
  FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/pulls/$n"
  jq -e 'type == "object" and has("title")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return pull request $n"
  jq -r '.title' <<<"$FORGEJO_BODY"
}

# strip_wip <title>: print the title without a leading `WIP:` or `[WIP]`.
strip_wip() {
  perl -pe 's/^\s*(?:WIP:|\[WIP\])\s*//i' <<<"$1"
}

case "$verb" in
  create)
    [ "$draft" -eq 0 ] || title="WIP: $title"
    if [ -z "$head_branch" ]; then
      head_branch="$(git symbolic-ref --short HEAD 2>/dev/null || true)"
      [ -n "$head_branch" ] || forgejo_die "$FORGEJO_EX_USAGE" "no current branch. Pass --head <branch>"
    fi
    if [ "$tool" = fj ]; then
      args=(pr create "$title" --head "$head_branch" --body-file "$body_file")
      [ -z "$base_branch" ] || args+=(--base "$base_branch")
      fj_run "${args[@]}"
      idx="$(grep -o '#[0-9][0-9]*' <<<"$FORGEJO_BODY" | head -n1 | tr -d '#')"
      [ -n "$idx" ] || forgejo_die "$FORGEJO_EX_FAIL" "fj did not print the new pull request number"
      printf '%s\t%s/pulls/%s\n' "$idx" "$base" "$idx" | forgejo_clean
    else
      if [ -z "$base_branch" ]; then
        FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO"
        base_branch="$(jq -r '.default_branch // empty' <<<"$FORGEJO_BODY")"
        [ -n "$base_branch" ] || forgejo_die "$FORGEJO_EX_FAIL" "cannot read the default branch. Pass --base <branch>"
      fi
      jq -n --arg t "$title" --rawfile b "$body_file" --arg base "$base_branch" --arg head "$head_branch" \
        '{title: $t, body: $b, base: $base, head: $head}' >"$tmp/req.json"
      forgejo_write "$tool" POST "repos/$FORGEJO_REPO/pulls" "$tmp/req.json"
      need_pr
      jq -r '[(.number | tostring), .html_url] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    fi
    ;;
  edit)
    if [ "$tool" = fj ]; then
      fj_run pr edit "$n" title "$title"
    else
      has_body=0
      [ -z "$body_file" ] || has_body=1
      has_base=0
      [ -z "$base_branch" ] || has_base=1
      jq -n --arg t "$title" --argjson ht "$have_title" --rawfile b "${body_file:-/dev/null}" --argjson hb "$has_body" \
        --arg base "$base_branch" --argjson hbase "$has_base" \
        '(if $ht == 1 then {title: $t} else {} end) + (if $hb == 1 then {body: $b} else {} end)
         + (if $hbase == 1 then {base: $base} else {} end)' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/pulls/$n" "$tmp/req.json"
      need_pr
    fi
    echo ok
    ;;
  ready | draft)
    current="$(read_title)"
    bare="$(strip_wip "$current")"
    if [ "$verb" = ready ]; then new="$bare"; else new="WIP: $bare"; fi
    if [ "$new" != "$current" ]; then
      jq -n --arg t "$new" '{title: $t}' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/pulls/$n" "$tmp/req.json"
      need_pr
    fi
    echo ok
    ;;
  close)
    if [ "$tool" = fj ]; then
      fj_run pr close "$n"
    else
      printf '{"state":"closed"}' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/pulls/$n" "$tmp/req.json"
      need_pr
    fi
    echo ok
    ;;
  merge)
    if [ "$tool" = fj ]; then
      args=(pr merge "$n" --method "$method")
      [ "$delete_branch" -eq 0 ] || args+=(--delete)
      fj_run "${args[@]}"
    else
      jq -n --arg d "$method" --argjson del "$delete_branch" \
        '{Do: $d} + (if $del == 1 then {delete_branch_after_merge: true} else {} end)' >"$tmp/req.json"
      # Keep the error body of a refused call, so the script can print the reason of the server.
      err="$tmp/err.txt"
      : >"$err"
      if ! FORGEJO_BODY="$(FORGEJO_ERR_FILE="$err" forgejo_api_call "$tool" "repos/$FORGEJO_REPO/pulls/$n/merge" POST "$tmp/req.json" 2>/dev/null)"; then
        said="$(jq -rR 'fromjson? | select(type == "object") | .message // empty' <"$err" 2>/dev/null | head -n1 || true)"
        merge_fail "$tool" "$said"
      fi
      # The merge call answers with an empty body, and live it once answered 200 for a draft pull
      # request that stayed unmerged. So read the pull request back and say ok only when it is merged.
      FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/pulls/$n"
      jq -e '.merged == true' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
        || merge_fail "$tool" "the merge call answered, but pull request $n is not merged"
    fi
    echo ok
    ;;
  rebase)
    FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/pulls/$n"
    jq -e 'type == "object" and has("body")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return pull request $n"
    jq -j '.body // ""' <<<"$FORGEJO_BODY" >"$tmp/old.txt"
    grep -q '<!-- rebase-check -->' "$tmp/old.txt" \
      || forgejo_die "$FORGEJO_EX_FAIL" "pull request $n has no rebase box. Only a Renovate pull request has one"
    if grep -qE '^[[:space:]]*- \[[xX]\][[:space:]]*<!-- rebase-check -->' "$tmp/old.txt"; then
      echo already
    else
      perl -pe 's/^(\s*- )\[ \](\s*<!-- rebase-check -->)/$1\[x\]$2/' "$tmp/old.txt" >"$tmp/new.txt"
      jq -n --rawfile b "$tmp/new.txt" '{body: $b}' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/pulls/$n" "$tmp/req.json"
      need_pr
      echo ok
    fi
    ;;
  comment)
    jq -n --rawfile b "$body_file" '{body: $b}' >"$tmp/req.json"
    forgejo_write "$tool" POST "repos/$FORGEJO_REPO/issues/$n/comments" "$tmp/req.json"
    jq -e 'type == "object" and has("id")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the comment"
    jq -r '[(.id | tostring), .html_url] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
esac

forgejo_tool_line "$tool"
