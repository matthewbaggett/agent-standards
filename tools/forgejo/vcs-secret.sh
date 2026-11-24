#!/usr/bin/env bash
# List, set, or delete the Actions secrets of the repo.
#
# Answers: which secrets does the repo have, and how does a session add, change, or remove one
# without the value reaching a command line, a log, or the transcript? See
# docs/Topics/Forgejo-Scripts.md.
#
# Output, tab-separated, no header:
#   list    one row for each secret: name, created. The server never returns a value, so the
#           script can't print one. The created column is an ISO 8601 time, or empty.
#   set     ok
#   delete  ok
#
# The value of `set` comes from a file, from stdin, or from an environment variable. It never
# comes from an argument, because an argument shows in `ps` and in the transcript of a session.
# The script writes the value to a request file inside a private temporary folder (mode 700),
# sends it, and removes the folder on exit. It never prints the value, not even on a failure.
# One trailing newline run is cut from the value, so `echo x | forgejo-secret.sh set NAME --value-file -`
# stores `x`. Newlines inside the value stay, so a multi-line key works.
#
# The script does no prose lint, because a secret is not prose. It does not read the name from
# prose either: a name holds letters, digits, and `_`, and does not start with a digit.
#
# Tools, tried in this order: tea, curl. `tea` and `curl` here mean the raw API, with the login
# of `tea` or `~/.netrc`. `fj` has no secret command that takes a value from a file, so it is not
# tried. FORGEJO_TOOL=tea|curl forces one tool. The script prints `forgejo: tool=<x>` on stderr.
# A write makes one attempt. It never falls back to another tool.
#
# The script runs `vcs secret <verb>` of the vcs binary when the binary has that verb. A machine
# with no binary keeps the old path below. A later release drops the old path.
#
# Usage: forgejo-secret.sh list [--repo owner/name]
#        forgejo-secret.sh set <name> (--value-file <file|-> | --from-env <VAR>) [--repo owner/name]
#        forgejo-secret.sh delete <name> [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed, or the secret is not found.
# Exit 64 = usage error, or the value is empty.
# Exit 69 = no usable tool.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/forgejo-lib.sh
# shellcheck disable=SC1091
. "$here/forgejo-lib.sh"

# Hand the call to the binary when it knows the verb. A binary without the verb answers
# `no verb` with exit 64. The probe uses an unknown flag, so it stops at the usage check and
# reaches no server.
vcs_bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
if [ -n "$vcs_bin" ] && [ -x "$vcs_bin" ]; then
  case "${1:-}" in
    list | set | delete)
      probe="$("$vcs_bin" secret "$1" --probe 2>&1 </dev/null || true)"
      case "$probe" in
        *'no verb'*) ;;
        *)
          # shellcheck source=tools/forgejo/vcs-bin-lib.sh
          . "$here/vcs-bin-lib.sh"
          verb="$1"
          shift
          vcs_exec "vcs-secret.sh" secret "$verb" "$@"
          ;;
      esac
      ;;
  esac
fi

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in
  list | set | delete) ;;
  *) usage ;;
esac

repo=""
value_file=""
from_env=""
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --value-file) [ "$verb" = set ] && [ $# -ge 2 ] || usage; value_file="$2"; shift 2 ;;
    --from-env) [ "$verb" = set ] && [ $# -ge 2 ] || usage; from_env="$2"; shift 2 ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done

case "$verb" in
  list)
    [ "${#pos[@]}" -eq 0 ] || usage
    ;;
  set | delete)
    [ "${#pos[@]}" -eq 1 ] || usage
    [[ "${pos[0]}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] \
      || forgejo_die "$FORGEJO_EX_USAGE" "a secret name holds letters, digits, and _, and does not start with a digit"
    ;;
esac
if [ "$verb" = set ]; then
  # Exactly one source for the value.
  [ -n "$value_file" ] || [ -n "$from_env" ] || usage
  [ -z "$value_file" ] || [ -z "$from_env" ] || forgejo_die "$FORGEJO_EX_USAGE" "give --value-file or --from-env, not both"
  [ -z "$from_env" ] || [[ "$from_env" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] \
    || forgejo_die "$FORGEJO_EX_USAGE" "--from-env takes a variable name"
fi

# `mktemp -d` makes the folder with mode 700.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Read the value before any tool runs, into a file that only this user can read.
if [ "$verb" = set ]; then
  umask 077
  if [ -n "$from_env" ]; then
    [ "${!from_env+x}" = x ] || forgejo_die "$FORGEJO_EX_USAGE" "the variable $from_env is not set"
    printf '%s' "${!from_env}" >"$tmp/value"
  elif [ "$value_file" = "-" ]; then
    cat >"$tmp/value" || forgejo_die "$FORGEJO_EX_USAGE" "cannot read the value from stdin"
  else
    cat -- "$value_file" >"$tmp/value" 2>/dev/null || forgejo_die "$FORGEJO_EX_USAGE" "cannot read the value from $value_file"
  fi
  jq -n --rawfile v "$tmp/value" '{data: ($v | sub("\n+$"; ""))}' >"$tmp/req.json"
  jq -e '.data != ""' "$tmp/req.json" >/dev/null || forgejo_die "$FORGEJO_EX_USAGE" "the value is empty. Nothing was sent"
  rm -f "$tmp/value"
fi

forgejo_resolve_repo "$repo"

forgejo_pick tea curl
tool="$FORGEJO_PICKED"

case "$verb" in
  list)
    FORGEJO_TOOL="$tool" forgejo_api_pages "repos/$FORGEJO_REPO/actions/secrets"
    jq -r '.[] | [
        ((.name // "") | gsub("[\t\n\r]"; " ")),
        ((.created_at // .created // "") | gsub("[\t\n\r]"; " "))
      ] | join("\t")' <<<"$FORGEJO_BODY" | forgejo_clean
    ;;
  set)
    # PUT makes the secret or replaces it. The server answers 201 or 204, with no body.
    forgejo_write "$tool" PUT "repos/$FORGEJO_REPO/actions/secrets/${pos[0]}" "$tmp/req.json"
    echo ok
    ;;
  delete)
    forgejo_write "$tool" DELETE "repos/$FORGEJO_REPO/actions/secrets/${pos[0]}"
    echo ok
    ;;
esac

forgejo_tool_line "$tool"
