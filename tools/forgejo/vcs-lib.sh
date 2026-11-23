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
# Exit codes: 0 ok, 1 call failed or not found, 64 usage error, 65 the prose lint found a problem,
# 69 no usable tool or no working linter, 77 the server refused the token (a read that sets
# FORGEJO_ERR_FILE: forgejo-protection.sh and forgejo-runners.sh).
#
# This file sets no shell options. The script that sources it owns `set -euo pipefail`.

# The sourcing script reads FORGEJO_PICKED, FORGEJO_BODY, and the exit code names.
# shellcheck disable=SC2034

FORGEJO_EX_FAIL=1
FORGEJO_EX_USAGE=64
FORGEJO_EX_LINT=65
FORGEJO_EX_NOTOOL=69
FORGEJO_EX_DENIED=77

# The real folder of this file, with symlinks resolved. A consuming project links a script into its
# bin/, so the folder comes from the file itself, never from the caller or from PATH.
FORGEJO_LIB_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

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

# forgejo_stage_body <src> <dest>: read a body file once into <dest>. The script lints <dest> and
# sends <dest>, so a change to <src> after this call can't reach the tracker. Exits 64 when <src>
# can't be read or holds no text.
forgejo_stage_body() {
  FORGEJO_LINT_SRC="$1"
  cat -- "$1" >"$2" 2>/dev/null || forgejo_die "$FORGEJO_EX_USAGE" "cannot read a body from $1"
  [ -s "$2" ] || forgejo_die "$FORGEJO_EX_USAGE" "cannot read a body from $1"
}

# forgejo_lint_file <file>: run the ASD-STE100 prose lint on a file. A finding prints on stderr
# and exits 65. A linter that is missing, not executable, or exits with any other code exits 69.
# Nothing turns it off. No flag, no variable, and no PATH entry changes which linter runs: the
# path comes from the folder of this file, `tools/vale/lint-prose.sh`. That path is right in the
# agent-standards repo and in a consuming project's submodule alike.
# Every script that sends text calls this on every title, body, and comment, before any tool call.
forgejo_lint_file() {
  local file="$1" kind="${2:-text}" linter="$FORGEJO_LIB_DIR/../vale/lint-prose.sh" out rc=0 src="${FORGEJO_LINT_SRC:-}" shown edit
  # The file the caller named, when it is a real file. A title, or text on stdin, has none: the
  # hints then say to rewrite the text and check it inline.
  case "$src" in - | /dev/* | "") src="" ;; esac
  # An AI-attribution line is refused here, at send time. The hook can only read a body file that
  # exists when it runs. A body that the same command writes, or that arrives on stdin, skips it.
  # Keep the pattern the same as TRAILER_RE in hooks/vcs-guard.sh.
  if grep -Eiq -- 'Co-Authored-By:.*(Claude|Anthropic)|noreply@anthropic\.com|Generated with \[?Claude|🤖' "$file" 2>/dev/null; then
    forgejo_die "$FORGEJO_EX_LINT" "the $kind carries an AI-attribution line (Co-Authored-By: Claude, Generated with Claude Code, or similar). The project rules forbid it, and they beat the platform default that asks for one. Delete that line from ${src:-the $kind}, then run the command again. Nothing was sent"
  fi
  if [ ! -f "$linter" ] || [ ! -x "$linter" ]; then
    forgejo_die "$FORGEJO_EX_NOTOOL" "the prose linter is missing or not executable: $linter. It comes from the agent-standards checkout. In a consuming project, run: git submodule update --init .claude/agent-standards. In agent-standards itself, run: git checkout -- tools/vale/lint-prose.sh. Then run the command again. Nothing was sent"
  fi
  out="$("$linter" "$file" 2>&1)" || rc=$?
  case "$rc" in
    0) return 0 ;;
    1)
      printf 'In the %s:\n%s\n' "$kind" "$out" >&2
      shown="$(forgejo_rel_path "$linter")"
      if [ -n "$src" ]; then
        edit="Edit $src"
        printf 'forgejo: %s, then check it alone: %s %s\n' "$edit" "$shown" "$src" >&2
      else
        printf 'forgejo: Rewrite the %s, then check it alone: %s "<the new %s>"\n' "$kind" "$shown" "$kind" >&2
      fi
      forgejo_die "$FORGEJO_EX_LINT" "the prose lint found problems in the $kind. Apply the fixes above, check the text with the command above, then run this command again. Nothing was sent"
      ;;
    *)
      printf '%s\n' "$out" >&2
      forgejo_die "$FORGEJO_EX_NOTOOL" "the prose linter could not run (exit $rc). Install what the line above names (mise install), then run the command again. Nothing was sent"
      ;;
  esac
}

# forgejo_rel_path <path>: print <path> relative to the repository root when it sits under the root,
# and unchanged when it does not. A fix hint names a command that the reader can copy.
forgejo_rel_path() {
  local p top
  p="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)/$(basename "$1")"
  top="$(git rev-parse --show-toplevel 2>/dev/null && true)"
  [ -z "$top" ] || top="$(cd "$top" && pwd -P)"
  case "$p" in "$top"/*) p="${p#"$top"/}" ;; esac
  printf '%s\n' "$p"
}

# forgejo_is_claim_line <file>: succeeds when the whole file is one claim line and nothing else.
# The shape is the one in docs/Topics/VCS.md, "The claim line":
#   ⏳ claim host=<h> session=<s> pid=<p> since=<t>
# Each value is one token of letters, digits, and . _ : ? - only. The file may end with one
# newline. Any other line, a blank line, a carriage return, a space before or after, or a fifth
# field fails the test. A comment that fails it is not a claim line, so it gets the lint.
forgejo_is_claim_line() {
  local text re LC_ALL=C
  re='^⏳ claim host=[A-Za-z0-9._:?-]+ session=[A-Za-z0-9._:?-]+ pid=[A-Za-z0-9._:?-]+ since=[A-Za-z0-9._:?-]+$'
  # `x` keeps the shell from trimming trailing newlines. LC_ALL=C makes the test byte-exact.
  text="$(cat -- "$1" 2>/dev/null; printf x)"
  text="${text%x}"
  text="${text%$'\n'}"
  case "$text" in *$'\n'* | *$'\r'*) return 1 ;; esac
  [[ "$text" =~ $re ]]
}

# forgejo_lint_comment <file>: the lint for the text of a comment. An exact claim line skips the
# prose lint, because it is four key=value fields, not a sentence (decided 2026-10-04, issue
# 217). Every other comment goes to forgejo_lint_file, with every rule of it: a finding exits 65,
# and a missing or broken linter exits 69. No flag or variable changes this. Only the comment
# verbs call it. A title, an issue body, and a pull request body always get the full lint.
forgejo_lint_comment() {
  forgejo_is_claim_line "$1" || forgejo_lint_file "$1" comment
}

# forgejo_trace_value <text>: one safe token for a trace field. A character outside
# letters, digits, and . _ : / ? - becomes _. A run of hyphens becomes one, so the value can
# never hold the two hyphens that would end the HTML comment early. Empty text gives ?.
forgejo_trace_value() {
  local v
  v="$(printf '%s' "${1:-}" | tr -c 'A-Za-z0-9._:/?-' '_' | sed 's/--*/-/g')"
  printf '%s' "${v:-?}"
}

# forgejo_trace_stamp <file> [skill[:step]]: put one hidden line at the end of a body that a
# script is about to send. The line is an HTML comment, so Forgejo does not render it:
#   <!-- trace skill=<s> step=<n> session=<id> host=<h> at=<utc> -->
# It says where the write came from (issue 2372 follow-up). It goes last, after one blank line,
# because the tracker shows the first bytes of a body as a short description in a hover card.
# Those bytes must hold the text, not the marker. The skill and the step come from the
# argument, which a script fills from `--trace <skill>[:<step>]` or `$FORGEJO_TRACE`. The session
# comes from `$CLAUDE_CODE_SESSION_ID` and the host from `hostname -s`. A field with no value is
# `?`. A body that already holds a trace line (an edit of a body that was read back from the
# tracker) loses that line first, so a body never holds two. The old line may be the last line
# (the current place) or the first line (the place before the move). An exact claim line is not
# stamped, because every reader finds a claim by its first line. Call this after the lint, so
# the marker never reaches the prose linter. Nothing turns it off.
forgejo_trace_stamp() {
  local file="$1" trace="${2:-}" skill step="" out text
  forgejo_is_claim_line "$file" && return 0
  skill="${trace%%:*}"
  case "$trace" in *:*) step="${trace#*:}" ;; esac
  out="$file.trace"
  # Read the text without the old trace line, and without trailing blank lines.
  text="$(perl -0777 -pe '
    s/\A<!-- trace [^\n]* -->\n?//;
    s/\n*<!-- trace [^\n]* -->\s*\z//;
    s/\n+\z//;
  ' -- "$file"; printf x)"
  text="${text%x}"
  {
    if [ -n "$text" ]; then printf '%s\n\n' "$text"; fi
    printf '<!-- trace skill=%s step=%s session=%s host=%s at=%s -->\n' \
      "$(forgejo_trace_value "$skill")" "$(forgejo_trace_value "$step")" \
      "$(forgejo_trace_value "${CLAUDE_CODE_SESSION_ID:-}")" \
      "$(forgejo_trace_value "$(hostname -s 2>/dev/null || true)")" \
      "$(date -u +%FT%TZ)"
  } >"$out"
  cat -- "$out" >"$file"
  rm -f -- "$out"
}

# forgejo_lint_title <tmpdir> <title> [kind]: lint a one-line title. The kind names the text in a
# finding, and is `title` by default. A pull request title may start with the draft marker
# `WIP:` or `[WIP]`. The lint reads the title without that marker, because the version control
# rules need it and the lint calls it an abbreviation with no definition (issue 406). Only a
# leading marker is dropped. The same letters in the middle of a title get the normal check.
# Only a pull request title takes the marker, so only forgejo-pr.sh passes `pr-title`.
forgejo_lint_title() {
  local text="$2" kind="${3:-title}"
  if [ "$kind" = pr-title ]; then
    text="$(perl -pe 's/^\s*(?:WIP:|\[WIP\])\s*//i' <<<"$text")"
    kind=title
  fi
  printf '%s\n' "$text" >"$1/title.txt"
  FORGEJO_LINT_SRC=""
  forgejo_lint_file "$1/title.txt" "$kind"
}

# forgejo_git_broken_die: exits 1 with the real cause when git itself fails here. A broken .git
# (a wiped history, or empty folders only) made "no origin remote" and "cannot read the host"
# look like a remote fault (issue 408). Returns 0 and prints nothing when git works.
forgejo_git_broken_die() {
  git rev-parse --git-dir >/dev/null 2>&1 && return 0
  forgejo_die "$FORGEJO_EX_FAIL" "this isn't a git repository (git rev-parse --git-dir fails in $(pwd -P)). The .git folder may be broken or empty. The history may have vanished. Check .git before you look at the remote"
}

# forgejo_warn_wrong_folder <owner/name of origin>: warns on stderr when the folder is not the
# project. The project repo is FORGEJO_PROJECT_REPO, else the `origin` of CLAUDE_PROJECT_DIR. A
# session that runs a script from another checkout, such as the agent-standards submodule, would
# act on the wrong repo without a word (lexi issue 3). The warning stops nothing, and it stays
# silent when the project is unknown or the repos match. Pass --repo to name the repo on purpose.
forgejo_warn_wrong_folder() {
  local actual="${1:-}" want="${FORGEJO_PROJECT_REPO:-}" url=""
  [ -n "$actual" ] || return 0
  if [ -z "$want" ] && [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "$CLAUDE_PROJECT_DIR" ]; then
    url="$(git -C "$CLAUDE_PROJECT_DIR" remote get-url origin 2>/dev/null || true)"
    want="$(sed -E 's#^(https?://[^/]+/|ssh://[^/]+/|[^@]+@[^:]+:)##; s#\.git$##' <<<"$url")"
  fi
  [ -n "$want" ] || return 0
  [ "$(tr '[:upper:]' '[:lower:]' <<<"$want")" = "$(tr '[:upper:]' '[:lower:]' <<<"$actual")" ] && return 0
  printf 'forgejo: WARNING: origin of %s is %s, but the project repo is %s. This is probably the wrong folder. Run from the project root, or pass --repo %s\n' \
    "$(pwd -P)" "$actual" "$want" "$want" >&2
}

# forgejo_resolve_repo [owner/name [remote]]
# Sets FORGEJO_REPO (owner/name) and FORGEJO_HOST (the web host name). The first argument
# overrides the repo that `git remote get-url <remote>` gives. The remote is `origin` unless the
# second argument names another. The host always comes from the remote, or from FORGEJO_HOST.
forgejo_resolve_repo() {
  local override="${1:-}" remote="${2:-origin}" url="" host="" repo=""
  if [ -n "${FORGEJO_HOST:-}" ] && [ -n "$override" ]; then
    FORGEJO_REPO="$override"
    FORGEJO_REPO_IS_ORIGIN=0
    return 0
  fi
  url="$(git remote get-url "$remote" 2>/dev/null || true)"
  if [ -z "$url" ] && [ -z "$override" ]; then
    forgejo_git_broken_die
    forgejo_die "$FORGEJO_EX_FAIL" "no $remote remote. Pass --repo owner/name"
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
  # `fj` has no --repo flag. It reads the repo from the git remote. So `fj` can act only on the
  # repo of origin.
  FORGEJO_REPO_IS_ORIGIN=0
  [ -n "$repo" ] && [ "$FORGEJO_REPO" = "$repo" ] && FORGEJO_REPO_IS_ORIGIN=1
  [ -z "$override" ] && forgejo_warn_wrong_folder "$repo"
  if [ -z "$FORGEJO_HOST" ]; then
    forgejo_git_broken_die
    forgejo_die "$FORGEJO_EX_FAIL" "cannot read the host from the origin remote"
  fi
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

# forgejo_keep_error <text>: when FORGEJO_ERR_FILE is set, add the text of a failed call to it,
# one line each. It does nothing when the variable is unset.
forgejo_keep_error() {
  [ -z "${FORGEJO_ERR_FILE:-}" ] || printf '%s\n' "$1" >>"$FORGEJO_ERR_FILE"
}

# forgejo_check_denied <path>: when FORGEJO_ERR_FILE holds an answer that says the token is
# missing, too weak, or not an admin, exit 77 with one line on stderr. The line names the
# server's own words. Any other failure leaves the file alone, so the caller reports exit 1.
forgejo_check_denied() {
  local msg=""
  [ -n "${FORGEJO_ERR_FILE:-}" ] && [ -s "$FORGEJO_ERR_FILE" ] || return 0
  msg="$(jq -rR 'fromjson? | select(type == "object") | .message // empty
    | select(test("token (is required|does not have)|must be (an? )?(site )?admin|not (an )?admin|forbidden|permission"; "i"))' \
    <"$FORGEJO_ERR_FILE" 2>/dev/null | head -n1)"
  msg="${msg//$'\t'/ }"
  msg="${msg%.}"
  [ -n "$msg" ] || return 0
  forgejo_die "$FORGEJO_EX_DENIED" "the server refused the read of ${1%%\?*}: $msg. This read needs a token with the right scope. Nothing was changed"
}

# forgejo_tea_login: print the name of the tea login to use, or nothing. An agent posts as a
# robot account, not as the person. Order of choice:
#   1. $FORGEJO_TEA_LOGIN, when set. The value `default` turns the search off.
#   2. A login for FORGEJO_HOST named `forgejo-mcp`.
#   3. A login for FORGEJO_HOST whose user is `robot`.
# Nothing printed means tea picks its own login, as before. A tea call inside a checkout
# takes the first login that matches the remote, so this call pins the choice.
forgejo_tea_login() {
  case "${FORGEJO_TEA_LOGIN:-}" in
    default) return 0 ;;
    ?*) printf '%s\n' "$FORGEJO_TEA_LOGIN"; return 0 ;;
  esac
  tea login list -o simple 2>/dev/null | forgejo_clean | awk -v host="$FORGEJO_HOST" '
    index($0, host) {
      if ($1 == "forgejo-mcp") { print $1; found = 1; exit }
      if (!pick && $4 == "robot") pick = $1
    }
    END { if (!found && pick) print pick }'
}

# forgejo_api_call <tool> <path> [method] [json-file]: one call on /api/v1/<path>. The method
# defaults to GET. A json-file is the request body. Prints the body. Fails when the call fails,
# when the server answers with an error status, or when the body is an error object.
# `tea api` exits 0 on a 404 and prints the error object, so the body check matters.
forgejo_api_call() {
  local tool="$1" path="$2" method="${3:-GET}" data="${4:-}" out fail=--fail
  # A read that sets FORGEJO_ERR_FILE keeps each error body in that file, so `forgejo_api` can
  # tell a refused token from another failure. `curl --fail` drops the body of a 4xx answer.
  # `--fail-with-body` keeps it. Only a script that asks for the file gets that flag.
  [ -z "${FORGEJO_ERR_FILE:-}" ] || fail=--fail-with-body
  case "$tool" in
    tea)
      local login=() name
      name="$(forgejo_tea_login)"
      [ -z "$name" ] || login=(--login "$name")
      if [ -n "$data" ]; then
        out="$(tea api ${login[@]+"${login[@]}"} -X "$method" "$path" -d "@$data")" || return 1
      else
        out="$(tea api ${login[@]+"${login[@]}"} -X "$method" "$path")" || return 1
      fi
      ;;
    curl)
      if [ -n "$data" ]; then
        out="$(curl --silent --show-error "$fail" --netrc -X "$method" \
          -H 'Content-Type: application/json' --data "@$data" "https://$FORGEJO_HOST/api/v1/$path")" \
          || { forgejo_keep_error "$out"; return 1; }
      else
        out="$(curl --silent --show-error "$fail" --netrc -X "$method" "https://$FORGEJO_HOST/api/v1/$path")" \
          || { forgejo_keep_error "$out"; return 1; }
      fi
      ;;
    *) return 1 ;;
  esac
  if forgejo_is_error_body "$out"; then
    forgejo_keep_error "$out"
    return 1
  fi
  # A route that does not exist answers in plain text, and `tea api` exits 0 for it.
  [ "$out" = "404 page not found" ] && return 1
  printf '%s' "$out"
}

# forgejo_is_error_body <json>: succeeds when the body is Forgejo's error object, such as
# {"message":"...","url":"...","errors":[]}. The `errors` key may be missing: an unknown job log
# gives {"message":"...","url":"..."}. No other key may appear.
forgejo_is_error_body() {
  # An empty body, such as the answer to a DELETE, is not an error object. jq 1.6 exits 0 on
  # empty input even with -e, so test for it first.
  # Don't strip the text with `${1//[[:space:]]/}`. On a large body, such as a page of 50 CI
  # runs (750 KB), that bash expansion runs for minutes.
  grep -q '[^[:space:]]' <<<"$1" || return 1
  jq -e 'type == "object" and has("message") and has("url") and ((keys - ["message", "url", "errors"]) == [])' <<<"$1" >/dev/null 2>&1
}

# forgejo_write <tool> <method> <path> [json-file]: one write on /api/v1/<path>, through the tool
# that forgejo_pick chose. A write makes one attempt and never falls back to another tool, so a
# slow answer can't make a duplicate issue. Puts the body in FORGEJO_BODY and the tool in
# FORGEJO_USED. Exits 1 when the call fails.
forgejo_write() {
  local tool="$1" method="$2" path="$3" data="${4:-}"
  if FORGEJO_BODY="$(forgejo_api_call "$tool" "$path" "$method" "$data" 2>/dev/null)"; then
    FORGEJO_USED="$tool"
    return 0
  fi
  FORGEJO_USED="$tool"
  forgejo_die "$FORGEJO_EX_FAIL" "$tool failed on $method $path"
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
    if [ -n "${FORGEJO_TOOL:-}" ]; then
      forgejo_check_denied "$path"
      forgejo_die "$FORGEJO_EX_FAIL" "$t failed on $path"
    fi
  done
  [ "$tried" -eq 1 ] || forgejo_die "$FORGEJO_EX_NOTOOL" "no usable tool for $path. Needs tea or curl"
  forgejo_check_denied "$path"
  forgejo_die "$FORGEJO_EX_FAIL" "no tool could read $path"
}

# forgejo_api_retry <path> [attempts]: GET like forgejo_api, but make up to <attempts> tries (default
# 3), one after the other, with FORGEJO_RETRY_SLEEP seconds between them (default 2). A busy server
# answers `504 Gateway Timeout` to a read, and the same read works a moment later. Each try runs
# in a subshell, so a failed try never ends the script. After the last failed try it prints that
# try's message on stderr and returns its exit code. A usage error, a missing tool, or a refused
# token (64, 69, 77) can't change, so the function does not retry those. Call it without a
# subshell. It puts the body in FORGEJO_BODY and the tool in FORGEJO_USED.
forgejo_api_retry() {
  local path="$1" tries="${2:-3}" n=1 rc=0 tmp
  tmp="$(mktemp -d)"
  while :; do
    rc=0
    ( forgejo_api "$path"; printf '%s' "$FORGEJO_BODY" >"$tmp/body"; printf '%s' "$FORGEJO_USED" >"$tmp/tool" ) \
      2>"$tmp/err" || rc=$?
    if [ "$rc" -eq 0 ]; then
      FORGEJO_BODY="$(cat "$tmp/body")"
      FORGEJO_USED="$(cat "$tmp/tool")"
      rm -rf "$tmp"
      return 0
    fi
    case "$rc" in 64 | 69 | 77) break ;; esac
    [ "$n" -lt "$tries" ] || break
    echo "forgejo: try $n of $tries failed on ${path%%\?*}. Trying again" >&2
    sleep "${FORGEJO_RETRY_SLEEP:-2}"
    n=$((n + 1))
  done
  cat "$tmp/err" >&2
  rm -rf "$tmp"
  return "$rc"
}

# forgejo_api_pages <path> [max-pages]: GET every page of a list under /api/v1/<path> and put the
# rows in FORGEJO_BODY as one JSON array. It asks for 50 rows a page. It stops at an empty page, at
# a `null` page, a page that repeats the page before (some lists ignore `page` and send the same
# rows each time),
# or at the page cap (default 20). A reply that is not a list is an error. Call it without a
# subshell. FORGEJO_USED holds the tool of the last page.
forgejo_api_pages() {
  local path="$1" cap="${2:-20}" page=1 rows="[]" join="?" prev=""
  case "$path" in *\?*) join="&" ;; esac
  while [ "$page" -le "$cap" ]; do
    forgejo_api "${path}${join}limit=50&page=$page"
    # The timeline answers `null`, not `[]`, for a page past the end.
    ! jq -e '. == null' <<<"$FORGEJO_BODY" >/dev/null 2>&1 || break
    jq -e 'type == "array"' <<<"$FORGEJO_BODY" >/dev/null 2>&1 \
      || forgejo_die "$FORGEJO_EX_FAIL" "the server did not return a list for $path"
    [ "$(jq 'length' <<<"$FORGEJO_BODY")" -gt 0 ] || break
    [ "$FORGEJO_BODY" != "$prev" ] || break
    prev="$FORGEJO_BODY"
    rows="$(jq -s '.[0] + .[1]' <(printf '%s' "$rows") <(printf '%s' "$FORGEJO_BODY"))"
    page=$((page + 1))
  done
  FORGEJO_BODY="$rows"
}

# forgejo_status_rows <sha>: the newest status of each context of a commit, as one JSON array in
# FORGEJO_BODY. Each row is {context, status, target_url}. The rows come from the list of every
# status, not the combined view, because a one-call view can drop a row. Call it without a
# subshell. FORGEJO_USED holds the tool.
forgejo_status_rows() {
  forgejo_api_pages "repos/$FORGEJO_REPO/commits/$1/statuses"
  FORGEJO_BODY="$(jq -c 'sort_by(.id) | reverse | unique_by(.context)
    | map({context, status, target_url})' <<<"$FORGEJO_BODY")"
}

# forgejo_ci_summary <sha>: one word for the CI state of a commit, in FORGEJO_CI. It reads every
# commit status, keeps the newest row for each context, and takes the worst:
#   failure  any context is failure or error
#   pending  else any context is pending
#   warning  else any context is warning
#   success  else
#   none     the commit has no statuses
# It reads the statuses, not the combined view, because a one-call view can drop a row.
forgejo_ci_summary() {
  forgejo_status_rows "$1"
  FORGEJO_CI="$(jq -r '
    (map(.status)) as $s
    | if ($s | length) == 0 then "none"
      elif any($s[]; . == "failure" or . == "error") then "failure"
      elif any($s[]; . == "pending") then "pending"
      elif any($s[]; . == "warning") then "warning"
      else "success" end' <<<"$FORGEJO_BODY")"
}

# forgejo_tool_line: print `forgejo: tool=<x>` on stderr. Call it once, before the script ends.
forgejo_tool_line() {
  echo "forgejo: tool=${1:-${FORGEJO_USED:-none}}" >&2
}

# forgejo_url_base: the web address of the host, for turning `/o/r/actions/...` into a link.
forgejo_url_base() {
  printf 'https://%s' "$FORGEJO_HOST"
}
