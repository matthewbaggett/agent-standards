#!/usr/bin/env bash
# List the labels of the repo, make a new label, or rename one.
#
# Answers: which labels exist, with which colour, and how do I add or rename one without naming a
# tool? To put a label on an issue, see forgejo-issue.sh label. See docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each label: id, name, color, description. The color is six hex digits,
#           with no leading #.
#   create  ok
#   rename  ok
#
# The script lints the description before any tool runs. A finding, or a linter that can't run,
# sends nothing (exit 65 or 69). The script does not lint a name, because a name is a tag, not
# prose.
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj` is not tried. `fj repo labels view` prints the label colour only
# as a background colour code, and the clean step strips that code. So `fj` can't fill the
# color column. FORGEJO_TOOL=tea|curl forces one tool. The script prints
# `forgejo: tool=<x>` on stderr. A write makes one attempt. It never falls back to another tool.
#
# Usage: forgejo-label.sh list [--repo owner/name]
#        forgejo-label.sh create <name> <color> [--desc <text>] [--repo owner/name]
#        forgejo-label.sh rename <id> <name> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, the label exists already, or the id is not found.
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
  list | create | rename) ;;
  *) usage ;;
esac

repo=""
desc=""
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --desc) [ "$verb" = create ] && [ $# -ge 2 ] || usage; desc="$2"; shift 2 ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

case "$verb" in
  list)
    [ "${#pos[@]}" -eq 0 ] || usage
    ;;
  create)
    [ "${#pos[@]}" -eq 2 ] && [ -n "${pos[0]}" ] || usage
    [[ "${pos[1]}" =~ ^#?[0-9a-fA-F]{6}$ ]] || forgejo_die "$FORGEJO_EX_USAGE" "the color must be six hex digits, got: ${pos[1]}"
    ;;
  rename)
    [ "${#pos[@]}" -eq 2 ] && [[ "${pos[0]}" =~ ^[0-9]+$ ]] && [ -n "${pos[1]}" ] || usage
    ;;
esac
for text in ${pos[@]+"${pos[@]}"} "$desc"; do
  case "$text" in *$'\n'*) forgejo_die "$FORGEJO_EX_USAGE" "a name or a description must have one line" ;; esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Lint the description before any tool runs. No flag or variable turns the lint off. A name is a
# tag, not prose, so the lint skips it (decided 2026-10-04). A color and an id are not prose.
[ -z "$desc" ] || forgejo_lint_title "$tmp" "$desc" description

forgejo_resolve_repo "$repo"

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

# all_pages <path>: put every row of a paged list in FORGEJO_BODY, as one JSON array.
all_pages() {
  local page=1 rows="[]" join="?"
  case "$1" in *\?*) join="&" ;; esac
  while [ "$page" -le 20 ]; do
    FORGEJO_TOOL="$tool" forgejo_api "repos/$FORGEJO_REPO/$1${join}limit=50&page=$page"
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $1"
    [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
    rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
    page=$((page + 1))
  done
  FORGEJO_BODY="$rows"
}

# need_label: the body of a write holds a label object.
need_label() {
  jq -e 'type == "object" and has("id")' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
    || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return the label"
}

case "$verb" in
  list)
    all_pages labels
    jq -r '.[] | [
        (.id | tostring),
        ((.name // "") | gsub("[\t\n\r]"; " ")),
        ((.color // "") | ltrimstr("#")),
        ((.description // "") | gsub("[\t\n\r]"; " "))
      ] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
  create)
    # The server accepts a second label with the same name. Look first, so a repeat call can't
    # make a twin.
    all_pages labels
    if jq -e --arg n "${pos[0]}" 'any(.[]; .name == $n)' <<<"$FORGEJO_BODY" >/dev/null; then
      forgejo_die "$FORGEJO_EX_FAIL" "a label named ${pos[0]} exists already"
    fi
    color="${pos[1]#\#}"
    jq -n --arg n "${pos[0]}" --arg c "$color" --arg d "$desc" \
      '{name: $n, color: ("#" + $c)} + (if $d != "" then {description: $d} else {} end)' >"$tmp/req.json"
    forgejo_write "$tool" POST "repos/$FORGEJO_REPO/labels" "$tmp/req.json"
    need_label
    echo ok
    ;;
  rename)
    jq -n --arg n "${pos[1]}" '{name: $n}' >"$tmp/req.json"
    forgejo_write "$tool" PATCH "repos/$FORGEJO_REPO/labels/${pos[0]}" "$tmp/req.json"
    need_label
    echo ok
    ;;
esac

forgejo_tool_line "$tool"
