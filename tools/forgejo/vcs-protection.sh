#!/usr/bin/env bash
# List the branch protection rules of the repo, one line for each rule.
#
# Answers: which checks must pass before a merge, and how many reviews does it need? See
# docs/Topics/Forgejo-Scripts.md. A merge that Forgejo refuses with a green run points at this list.
#
# Output, tab-separated, no header: branch, required-contexts, required-approvals, push, admins.
#   branch              the rule name. It is a branch name, or a pattern such as release/*.
#   required-contexts   the contexts that must pass, as a comma list. Empty when the rule does not
#                       require status checks. Each context is a pattern, such as
#                       `CI / * (pull_request)`, and may hold spaces.
#   required-approvals  the number of approving reviews the rule needs.
#   push                who can push straight to the branch: none, whitelist, or all.
#   admins              yes when the rule binds admins too, else no.
# With a branch name, the script keeps the rules that cover that branch. A rule covers it when the
# rule name equals the branch, or the rule name is a pattern that matches it (`*` stops at a
# slash, `**` does not). No rule means no rows and exit 0: the branch has no protection.
#
# Tools: `fj` has no branch protection, so the order is `tea api`, then `curl --netrc`.
# FORGEJO_TOOL=tea|curl forces one. The script prints `forgejo: tool=<x>` on stderr.
#
# The list needs a token, even on a public repo. With no login the server answers 401, and the
# script exits 77 with one line on stderr. A `curl` with no `~/.netrc` line gives that.
#
# The script runs `vcs protection list` of the vcs binary when the binary has that verb. A
# machine with no binary keeps the old path below. A later release drops the old path.
#
# Usage: forgejo-protection.sh [<branch>] [--repo owner/name]
# Exit 0  = printed the rows (no rule is not an error).
# Exit 1  = the call failed.
# Exit 64 = usage error.
# Exit 69 = no usable tool.
# Exit 77 = the server refused the token. Nothing was read.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  probe="$("$vcs_bin" protection list --probe 2>&1 </dev/null || true)"
  case "$probe" in
    *'no verb'*) ;;
    *)
      # shellcheck source=tools/forgejo/vcs-bin-lib.sh
      . "$here/vcs-bin-lib.sh"
      vcs_exec "vcs-protection.sh" protection list "$@"
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

branch=""
repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$branch" ] || usage; branch="$1"; shift ;;
  esac
done
[ -z "$branch" ] || [[ "$branch" =~ ^[0-9A-Za-z._/@+-]+$ ]] || usage

forgejo_resolve_repo "$repo"

FORGEJO_ERR_FILE="$(mktemp)"
trap 'rm -f "$FORGEJO_ERR_FILE"' EXIT
export FORGEJO_ERR_FILE

forgejo_api_pages "repos/$FORGEJO_REPO/branch_protections"

# These are jq variables and a jq function, not shell.
# shellcheck disable=SC2016
jq -r --arg branch "$branch" '
  def esc: gsub("(?<c>[.+?^$()|{}\\[\\]\\\\])"; "\\\(.c)");
  def rx: "^" + (split("**") | map(split("*") | map(esc) | join("[^/]*")) | join(".*")) + "$";
  def name: (.rule_name // .branch_name // "");
  def yn: if . then "yes" else "no" end;
  map(select($branch == "" or name == $branch
    or (name as $n | ($n | length) > 0 and ($branch | test($n | rx)))))
  | .[]
  | [ name,
      (if .enable_status_check then ((.status_check_contexts // []) | join(",")) else "" end),
      ((.required_approvals // 0) | tostring),
      (if (.enable_push // false) | not then "none"
       elif (.enable_push_whitelist // false) then "whitelist"
       else "all" end),
      ((.apply_to_admins // false) | yn) ]
  | map(tostring | gsub("[\t\n\r]"; " "))
  | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean

forgejo_tool_line
