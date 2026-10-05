#!/usr/bin/env bash
# Start one run of a workflow that has a `workflow_dispatch` trigger.
#
# Answers: how does a session start a safe manual run of a scheduled workflow, without waiting for
# its timer? See docs/Topics/Forgejo-Scripts.md. The caller decides whether the run is safe. See
# the triage-loop skill, "A run that waits on its timer".
#
# Output: `ok` on success. The server answers 204 with no body, so the script prints no run id.
# Find the run afterwards with forgejo-ci-runs.sh.
#
# The script sends no prose, so it does no lint. A workflow file name holds letters, digits, `.`,
# `_`, and `-`, and ends in `.yml` or `.yaml`. A ref (branch or tag) holds none of a space, a
# control character, or `..`.
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj actions dispatch` exists, but a write that sends no text uses the
# raw API, as forgejo-secret.sh does, so `fj` is not tried. FORGEJO_TOOL=tea|curl forces one tool.
# The script prints `forgejo: tool=<x>` on stderr. A write makes one attempt. It never falls back
# to another tool.
#
# Usage: forgejo-workflow.sh dispatch <workflow-file> --ref <branch|tag> [--repo owner/name]
# Exit 0  = the server accepted the dispatch.
# Exit 1  = the call failed, or the workflow or the ref is not found.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
# shellcheck disable=SC1091
. "$here/forgejo-lib.sh"

usage() {
  sed -n 's/^# Usage: /usage: /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
[ "$verb" = dispatch ] || usage

repo=""
ref=""
wf=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --ref) [ $# -ge 2 ] || usage; ref="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$wf" ] || usage; wf="$1"; shift ;;
  esac
done
[ -n "$wf" ] && [ -n "$ref" ] || usage
[[ "$wf" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]] \
  || forgejo_die "$FORGEJO_EX_USAGE" "a workflow is a file name such as nightly.yml. Got: $wf"
case "$ref" in
  *..* | *" "* | *[[:cntrl:]]*) forgejo_die "$FORGEJO_EX_USAGE" "the ref is a branch or a tag name. Got: $ref" ;;
esac

forgejo_resolve_repo "$repo"

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
jq -n --arg ref "$ref" '{ref: $ref}' >"$tmp/req.json"

forgejo_write "$tool" POST "repos/$FORGEJO_REPO/actions/workflows/$wf/dispatches" "$tmp/req.json"
echo ok

forgejo_tool_line "$tool"
