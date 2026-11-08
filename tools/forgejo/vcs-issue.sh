#!/usr/bin/env bash
# Write to one issue: create, edit, label, close, or comment.
#
# Answers: how do I change the tracker without naming a tool? See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   create    index, url
#   comment   comment-id, url
#   edit      ok
#   label     ok
#   close     ok
#
# Text always comes from a file, never from the command line. `edit --body-file` rewrites the whole
# body of the issue. The script lints the title and the body before any tool runs. A finding, or a linter that can't run, sends nothing (exit 65 or 69).
#
# Tools, tried in this order for each verb. A tool must cover the whole call:
#   create   fj, tea, curl
#   edit     fj, tea, curl when only --title is set. tea, curl when --milestone or --body-file is
#            set. `fj issue edit body` takes the text on the command line, not a file
#   label    fj, tea, curl
#   close    fj, tea, curl
#   comment  tea, curl. `fj issue comment` prints no comment id
# `tea` and `curl` here mean the raw API, with the login of `tea` or `~/.netrc`. `fj` can act
# only on the repo of the origin remote, so --repo for another repo skips `fj`.
# FORGEJO_TOOL=fj|tea|curl forces one tool. The script prints `forgejo: tool=<x>` on stderr.
# A write makes one attempt. It never falls back to another tool after a failure.
#
# Every body that `create`, `edit`, and `comment` send gets a hidden trace line at the end
# (forgejo_trace_stamp in forgejo-lib.sh). `--trace <skill>[:<step>]` fills the skill and the
# step. `$FORGEJO_TRACE` is the fallback. An exact claim line gets no trace line.
#
# Usage: forgejo-issue.sh create <title> --body-file <file> [--repo owner/name]
#        forgejo-issue.sh edit <n> [--title <title>] [--milestone <title|id|none>] [--body-file <file>] [--repo owner/name]
#        forgejo-issue.sh label <n> [--add <label>]... [--rm <label>]... [--repo owner/name]
#        forgejo-issue.sh close <n> [--repo owner/name]
#        forgejo-issue.sh comment <n> --body-file <file> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or a label or milestone is not found.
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
  create | edit | label | close | comment) ;;
  *) usage ;;
esac

n=""
title=""
have_title=0
milestone=""
body_file=""
repo=""
trace="${FORGEJO_TRACE:-}"
add=()
rm=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:?}"; shift 2 ;;
    --trace) trace="${2:?}"; shift 2 ;;
    --body-file) body_file="${2:?}"; shift 2 ;;
    --title) [ "$verb" = edit ] || usage; title="${2:?}"; have_title=1; shift 2 ;;
    --milestone) [ "$verb" = edit ] || usage; milestone="${2:?}"; shift 2 ;;
    --add) [ "$verb" = label ] || usage; add+=("${2:?}"); shift 2 ;;
    --rm) [ "$verb" = label ] || usage; rm+=("${2:?}"); shift 2 ;;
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
    [ "$have_title" -eq 1 ] || [ -n "$milestone" ] || [ -n "$body_file" ] || usage
    [ "$have_title" -eq 0 ] || [ -n "$title" ] || usage
    ;;
  label)
    [[ "$n" =~ ^[0-9]+$ ]] && [ $((${#add[@]} + ${#rm[@]})) -gt 0 ] || usage
    ;;
  close)
    [[ "$n" =~ ^[0-9]+$ ]] || usage
    ;;
esac
# Only a verb that sends a body takes --body-file.
case "$verb" in create | edit | comment) ;; *) [ -z "$body_file" ] || usage ;; esac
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
[ "$have_title" -eq 0 ] || forgejo_lint_title "$tmp" "$title"

forgejo_resolve_repo "$repo"

fj_tools=""
[ "$FORGEJO_REPO_IS_ORIGIN" -eq 1 ] && fj_tools="fj"

# Pick the tool for the verb.
case "$verb" in
  comment) forgejo_pick tea curl ;;
  edit)
    if [ -n "$milestone" ] || [ -n "$body_file" ]; then forgejo_pick tea curl; else forgejo_pick $fj_tools tea curl; fi
    ;;
  *) forgejo_pick $fj_tools tea curl ;;
esac
tool="$FORGEJO_PICKED"

base="https://$FORGEJO_HOST/$FORGEJO_REPO"

# api_read <path>: a read with the picked tool only.
api_read() {
  FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/$1"
}

# all_pages <path>: put every row of a paged list in FORGEJO_BODY, as one JSON array.
all_pages() {
  local page=1 rows="[]" join="?"
  case "$1" in *\?*) join="&" ;; esac
  while [ "$page" -le 20 ]; do
    api_read "$1${join}limit=50&page=$page"
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $1"
    [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
    rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
    page=$((page + 1))
  done
  FORGEJO_BODY="$rows"
}

# label_id <name>: print the id of a label, or exit 1.
label_ids_loaded=0
label_rows="[]"
label_id() {
  local id
  if [ "$label_ids_loaded" -eq 0 ]; then
    all_pages labels
    label_rows="$FORGEJO_BODY"
    label_ids_loaded=1
  fi
  id="$(jq -r --arg n "$1" '[.[] | select(.name == $n)] | first | .id // empty' <<<"$label_rows")"
  [ -n "$id" ] || forgejo_die "$FORGEJO_EX_FAIL" "no label named: $1"
  printf '%s' "$id"
}

# fj_run <args>: run fj. A failure, or a "doesn't exist" message, is a failure. `fj issue edit
# labels --add` exits 0 for a label that doesn't exist. This check closes that hole.
fj_run() {
  local out rc=0
  out="$(fj "$@" 2>&1)" || rc=$?
  out="$(forgejo_clean <<<"$out")"
  if [ "$rc" -ne 0 ] || grep -qiE "doesn't exist|does not exist|not found|^error" <<<"$out"; then
    FORGEJO_USED=fj
    forgejo_die "$FORGEJO_EX_FAIL" "fj failed: $(head -n1 <<<"$out")"
  fi
  FORGEJO_BODY="$out"
  FORGEJO_USED=fj
}

# need_issue: the body of a write holds an issue object.
need_issue() {
  jq -e 'type == "object" and has("number")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the issue"
}

case "$verb" in
  create)
    if [ "$tool" = fj ]; then
      fj_run issue create "$title" --body-file "$body_file"
      idx="$(grep -o '#[0-9][0-9]*' <<<"$FORGEJO_BODY" | head -n1 | tr -d '#')"
      [ -n "$idx" ] || forgejo_die "$FORGEJO_EX_FAIL" "fj did not print the new issue number"
      printf '%s\t%s/issues/%s\n' "$idx" "$base" "$idx" | forgejo_clean
    else
      jq -n --arg t "$title" --rawfile b "$body_file" '{title: $t, body: $b}' >"$tmp/req.json"
      forgejo_write "$tool" POST "repos/$FORGEJO_REPO/issues" "$tmp/req.json"
      need_issue
      jq -r '[(.number | tostring), .html_url] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    fi
    ;;
  edit)
    if [ "$tool" = fj ]; then
      fj_run issue edit "$n" title "$title"
    else
      mid=-1
      if [ -n "$milestone" ]; then
        if [ "$milestone" = none ]; then
          mid=0
        else
          all_pages "milestones?state=all"
          mid="$(jq -r --arg m "$milestone" '[.[] | select(.title == $m or (.id | tostring) == $m)] | first | .id // empty' <<<"$FORGEJO_BODY")"
          [ -n "$mid" ] || forgejo_die "$FORGEJO_EX_FAIL" "no milestone named: $milestone"
        fi
      fi
      # A milestone id of -1 means "leave it alone". Milestone 0 clears it.
      hb=0
      : >"$tmp/empty.txt"
      if [ -n "$body_file" ]; then hb=1; else body_file="$tmp/empty.txt"; fi
      jq -n --arg t "$title" --argjson ht "$have_title" --argjson m "$mid" --argjson hb "$hb" --rawfile b "$body_file" \
        '(if $ht == 1 then {title: $t} else {} end) + (if $m >= 0 then {milestone: $m} else {} end) + (if $hb == 1 then {body: $b} else {} end)' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/issues/$n" "$tmp/req.json"
      need_issue
    fi
    echo ok
    ;;
  label)
    if [ "$tool" = fj ]; then
      for l in ${add[@]+"${add[@]}"}; do fj_run issue edit "$n" labels --add "$l"; done
      for l in ${rm[@]+"${rm[@]}"}; do fj_run issue edit "$n" labels --rm "$l"; done
    else
      # Look up every id first, so an unknown label changes nothing.
      ids=()
      for l in ${add[@]+"${add[@]}"}; do ids+=("$(label_id "$l")"); done
      rmids=()
      for l in ${rm[@]+"${rm[@]}"}; do rmids+=("$(label_id "$l")"); done
      if [ "${#ids[@]}" -gt 0 ]; then
        printf '%s\n' "${ids[@]}" | jq -sc '{labels: .}' >"$tmp/req.json"
        forgejo_write "$tool" POST "repos/$FORGEJO_REPO/issues/$n/labels" "$tmp/req.json"
      fi
      for id in ${rmids[@]+"${rmids[@]}"}; do
        forgejo_write "$tool" DELETE "repos/$FORGEJO_REPO/issues/$n/labels/$id"
      done
    fi
    echo ok
    ;;
  close)
    if [ "$tool" = fj ]; then
      fj_run issue close "$n"
    else
      printf '{"state":"closed"}' >"$tmp/req.json"
      forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/issues/$n" "$tmp/req.json"
      need_issue
    fi
    echo ok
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
