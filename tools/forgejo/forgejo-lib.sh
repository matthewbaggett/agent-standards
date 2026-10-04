#!/usr/bin/env bash
# Shared code for the Forgejo script pack. A script sources this file. Nobody runs it.
#
#   source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/forgejo-lib.sh"
#
# See docs/Plans/forgejo-script-pack.md for the design and docs/Topics/Forgejo-Scripts.md for
# the pack. The rules:
#
#   - A script tries `fj`, then `tea`, then `curl --netrc`. It uses the first tool that exists,
#     has a login for the host, and covers every column the script prints.
#   - `FORGEJO_TOOL=fj|tea|curl` forces one tool. A forced tool that can't do the job is an error.
#   - A script prints `forgejo: tool=<x>` on stderr when it ends. Stdout holds data only.
#   - Output is plain tab-separated text. `forgejo_clean` strips colour codes, U+2068, U+2069,
#     and `STYLE()` text.
#
# Exit codes: 0 ok, 1 call failed or not found, 64 usage error, 69 no usable tool.
#
# This file sets no shell options. The script that sources it owns `set -euo pipefail`.

# The sourcing script reads FORGEJO_PICKED, FORGEJO_BODY, and the exit code names.
# shellcheck disable=SC2034

FORGEJO_EX_FAIL=1
FORGEJO_EX_USAGE=64
FORGEJO_EX_NOTOOL=69

# The tool that answered the last call. `forgejo_tool_line` prints it.
FORGEJO_USED=""

forgejo_die() {
  local code="$1"
  shift
  echo "forgejo: $*" >&2
  exit "$code"
}

# Strip what a terminal-minded tool adds. Reads stdin, writes stdout. `fj` adds colour codes and
# bidi isolates. A `--style` quirk leaves `STYLE()` text. Every script pipes its output through
# this, whatever tool made it, so one test covers all three.
forgejo_clean() {
  perl -CS -pe 's/\e\[[0-9;]*m//g; s/[\x{2068}\x{2069}]//g; s/STYLE\(\)//g'
}

# forgejo_field: turn a value into one safe tab-field. Reads stdin. A tab, a newline, or a
# carriage return becomes a space.
forgejo_field() {
  tr '\t\n\r' '   '
}

# forgejo_resolve_repo [owner/name]
# Sets FORGEJO_REPO (owner/name) and FORGEJO_HOST (the web host name). The argument overrides
# `git remote get-url origin`. The host always comes from the remote, or from FORGEJO_HOST.
forgejo_resolve_repo() {
  local override="${1:-}" url="" host="" repo=""
  if [ -n "${FORGEJO_HOST:-}" ] && [ -n "$override" ]; then
    FORGEJO_REPO="$override"
    return 0
  fi
  url="$(git remote get-url origin 2>/dev/null || true)"
  if [ -z "$url" ] && [ -z "$override" ]; then
    forgejo_die "$FORGEJO_EX_FAIL" "no origin remote. Pass --repo owner/name"
  fi
  if [ -n "$url" ]; then
    if [[ "$url" =~ ^(https?|ssh)://([^@/]+@)?([^/:]+)(:[0-9]+)?/ ]]; then
      host="${BASH_REMATCH[3]}"
    elif [[ "$url" =~ ^[^@/]+@([^:]+): ]]; then
      host="${BASH_REMATCH[1]}"
    fi
    repo="$(sed -E 's#^(https?://[^/]+/|ssh://[^/]+/|[^@]+@[^:]+:)##; s#\.git$##' <<<"$url")"
  fi
  FORGEJO_HOST="${FORGEJO_HOST:-$host}"
  FORGEJO_REPO="${override:-$repo}"
  [ -n "$FORGEJO_HOST" ] || forgejo_die "$FORGEJO_EX_FAIL" "cannot read the host from the origin remote"
  [[ "$FORGEJO_REPO" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]] \
    || forgejo_die "$FORGEJO_EX_USAGE" "the repo must look like owner/name, got: $FORGEJO_REPO"
}

# forgejo_usable <tool>: succeeds when the tool exists and can reach FORGEJO_HOST.
#   fj    `fj auth list` names the host.
#   tea   `tea login list` names the host.
#   curl  the binary exists. A public repo needs no login, so a missing `~/.netrc` line is not
#         a reason to skip curl. `--netrc` sends the login when there is one.
forgejo_usable() {
  case "$1" in
    fj)
      command -v fj >/dev/null 2>&1 && fj auth list 2>/dev/null | forgejo_clean | grep -qF -- "$FORGEJO_HOST"
      ;;
    tea)
      command -v tea >/dev/null 2>&1 && tea login list -o simple 2>/dev/null | forgejo_clean | grep -qF -- "$FORGEJO_HOST"
      ;;
    curl)
      command -v curl >/dev/null 2>&1
      ;;
    *) return 1 ;;
  esac
}

# forgejo_pick <tool>...: choose the tool for one task. The arguments list the tools that
# cover the task, in order. Sets FORGEJO_PICKED. Exits 69 when none can run.
forgejo_pick() {
  local forced="${FORGEJO_TOOL:-}" t covered=" $* "
  FORGEJO_PICKED=""
  if [ -n "$forced" ]; then
    case "$forced" in
      fj | tea | curl) ;;
      *) forgejo_die "$FORGEJO_EX_USAGE" "FORGEJO_TOOL must be fj, tea, or curl. Got: $forced" ;;
    esac
    [[ "$covered" == *" $forced "* ]] \
      || forgejo_die "$FORGEJO_EX_NOTOOL" "$forced cannot do this task. Tools that can:$covered"
    forgejo_usable "$forced" || forgejo_die "$FORGEJO_EX_NOTOOL" "$forced is not installed or has no login for $FORGEJO_HOST"
    FORGEJO_PICKED="$forced"
    return 0
  fi
  for t in "$@"; do
    if forgejo_usable "$t"; then
      FORGEJO_PICKED="$t"
      return 0
    fi
  done
  forgejo_die "$FORGEJO_EX_NOTOOL" "no usable tool for this task. Needs one of:$covered"
}

# forgejo_api_call <tool> <path>: one GET on /api/v1/<path>. Prints the body. Fails when the
# call fails or the server answers with an error status.
forgejo_api_call() {
  local tool="$1" path="$2"
  case "$tool" in
    tea) tea api "$path" ;;
    curl) curl --silent --show-error --fail --netrc "https://$FORGEJO_HOST/api/v1/$path" ;;
    *) return 1 ;;
  esac
}

# forgejo_api <path>: GET /api/v1/<path>, where <path> starts with `repos/owner/name/`. It tries
# `tea api`, then `curl --netrc`, and honours FORGEJO_TOOL. Call it without a subshell. It
# puts the body in FORGEJO_BODY and the tool that answered in FORGEJO_USED.
forgejo_api() {
  local path="$1" t tried=0
  local order=(tea curl)
  if [ -n "${FORGEJO_TOOL:-}" ]; then
    case "$FORGEJO_TOOL" in
      fj | tea | curl) ;;
      *) forgejo_die "$FORGEJO_EX_USAGE" "FORGEJO_TOOL must be fj, tea, or curl. Got: $FORGEJO_TOOL" ;;
    esac
    order=("$FORGEJO_TOOL")
    [ "$FORGEJO_TOOL" != fj ] || forgejo_die "$FORGEJO_EX_NOTOOL" "fj cannot make this call. It has no raw API. Use tea or curl"
  fi
  for t in "${order[@]}"; do
    forgejo_usable "$t" || continue
    tried=1
    if FORGEJO_BODY="$(forgejo_api_call "$t" "$path" 2>/dev/null)"; then
      FORGEJO_USED="$t"
      return 0
    fi
    # A forced tool that fails is a failure. An unforced one falls through to the next tool.
    [ -z "${FORGEJO_TOOL:-}" ] || forgejo_die "$FORGEJO_EX_FAIL" "$t failed on $path"
  done
  [ "$tried" -eq 1 ] || forgejo_die "$FORGEJO_EX_NOTOOL" "no usable tool for $path. Needs tea or curl"
  forgejo_die "$FORGEJO_EX_FAIL" "no tool could read $path"
}

# forgejo_tool_line: print `forgejo: tool=<x>` on stderr. Call it once, before the script ends.
forgejo_tool_line() {
  echo "forgejo: tool=${1:-${FORGEJO_USED:-none}}" >&2
}

# forgejo_url_base: the web address of the host, for turning `/o/r/actions/...` into a link.
forgejo_url_base() {
  printf 'https://%s' "$FORGEJO_HOST"
}
