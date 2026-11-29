#!/usr/bin/env bash
# The stub harness for the Forgejo script tests. A test sources this file. Nobody runs it.
#
#   . "$(dirname "${BASH_SOURCE[0]}")/vcs-test-lib.sh"
#   ft_init
#   ft_tools fj tea curl            # which stubs exist on PATH
#   ft_fixture 'repos_o_r_...' '[...]'
#   ft_run "case name" script.sh args...
#   ft_summary
#
# PATH holds only the stubs and the plain tools a script needs, so a tool that a case leaves
# out is truly absent. The stubs:
#
#   fj    `auth list` prints the host unless STUB_FJ_LOGIN=none. Any other call is logged and
#         exits 1, so a script that calls `fj` for a task it can't do fails the test.
#   tea   `login list -o simple` prints the host unless STUB_TEA_LOGIN=none. `api <path>` prints
#         the fixture for the path. STUB_TEA_FAIL=1 makes `api` fail. STUB_TEA_FAIL_FIRST=<n> makes
#         the first <n> `api` calls of one run fail. STUB_TEA_404=1, `text`, or
#         `short` makes it answer a 404 body with exit 0, in three shapes.
#         STUB_TEA_403=1 makes it answer a refused-token body with exit 0. `other` gives a 403
#         about something else.
#   curl  prints the same fixture for the same path under /api/v1/. STUB_CURL_FAIL=1 fails.
#         STUB_CURL_HTTP=401 or 403 fails with exit 22 as a refused token does.
#
# A fixture key is the API path with every run of non-alphanumeric characters turned into `_`.
# A path with no fixture fails the call. Every stub call goes to $FT_WORK/calls.log.

# The test that sources this file reads FT_OUT, FT_ERR, and FT_RC.
# shellcheck disable=SC2034
FT_PASS=0
FT_FAIL=0
FT_HOST="git.grey.ooo"
FT_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A git hook or a worktree session can set these. They would point the temporary repo at the
# wrong place.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

ft_init() {
  FT_WORK="$(mktemp -d)"
  trap 'rm -rf "$FT_WORK"' EXIT
  # The deprecation line stays off, so a test that reads stderr sees only its own output. A test
  # of the line sets VCS_NO_DEPRECATION_WARNING=0 for its own call.
  export VCS_NO_DEPRECATION_WARNING=1
  mkdir -p "$FT_WORK/bin" "$FT_WORK/fix" "$FT_WORK/repo"
  : >"$FT_WORK/calls.log"
  export FT_WORK
  git init -q -b main "$FT_WORK/repo"
  git -C "$FT_WORK/repo" remote add origin "https://$FT_HOST/o/r.git"
  # The scripts run from a copy of the folder. A script finds its linter at ../vale/lint-prose.sh
  # next to its own lib, and nothing else. The copy holds a stub linter at that place. The scripts
  # have no test entry for the linter: no variable, flag, or PATH entry moves it. So the real
  # scripts never read anything that a caller can use to swap the linter.
  FT_TREE="$FT_WORK/tree"
  mkdir -p "$FT_TREE/tools/forgejo" "$FT_TREE/tools/vale"
  cp "$FT_HERE"/*.sh "$FT_TREE/tools/forgejo/"
  ft_linter clean
}

# ft_linter <clean|missing|noexec>: set the stub linter in the copy. A clean stub behaves by
# STUB_LINT: unset or `clean` exits 0. `finding` prints a finding and exits 1. `broken` exits 2.
# Every text it reads goes to $FT_WORK/linted.log. STUB_LINT_MUTATE=<file> makes it change that
# file as it runs, to prove that a change after the read doesn't reach the tracker.
ft_linter() {
  local l="$FT_TREE/tools/vale/lint-prose.sh"
  rm -f "$l"
  case "$1" in
    missing) return 0 ;;
  esac
  cat >"$l" <<'STUB'
#!/usr/bin/env bash
{ echo "--- lint"; cat "$1"; } >>"$FT_WORK/linted.log"
[ -z "${STUB_LINT_MUTATE:-}" ] || echo "TAMPERED" >>"$STUB_LINT_MUTATE"
case "${STUB_LINT:-clean}" in
  finding) echo "line 1: stub finding" ; exit 1 ;;
  broken) echo "lint-prose: stub is broken" >&2; exit 2 ;;
esac
echo "lint-prose: clean"
STUB
  chmod +x "$l"
  [ "$1" != noexec ] || chmod -x "$l"
  return 0
}

# ft_untrace: drop the hidden trace line that a script puts at the end of a body it sends
# (forgejo_trace_stamp), with the one blank line before it. Reads stdin, writes stdout. A test
# that compares the text of a body pipes the sent body through this.
ft_untrace() {
  perl -0777 -pe 's/\n?<!-- trace [^\n]* -->\s*\z//'
}

# Link the plain tools that the scripts need. Everything else stays off PATH.
ft_plain_tools() {
  local t p
  for t in env bash jq perl awk sed tr grep git cat dirname readlink head tail wc sort mktemp rm printf date hostname sleep basename cut sha256sum stat; do
    p="$(command -v "$t" 2>/dev/null || true)"
    case "$p" in /*) [ -e "$FT_WORK/bin/$t" ] || ln -s "$p" "$FT_WORK/bin/$t" ;; esac
  done
  return 0
}

# ft_tools <name>...: install exactly these stubs.
ft_tools() {
  rm -f "$FT_WORK/bin/fj" "$FT_WORK/bin/tea" "$FT_WORK/bin/curl"
  ft_plain_tools
  local t
  for t in "$@"; do
    "ft_make_$t"
  done
}

ft_make_fj() {
  cat >"$FT_WORK/bin/fj" <<'STUB'
#!/usr/bin/env bash
echo "fj $*" >>"$FT_WORK/calls.log"
if [ "$1 $2" = "auth list" ] && [ "${STUB_FJ_LOGIN:-}" != none ]; then
  printf 'git.grey.ooo\n'
  exit 0
fi
# Any other call prints $STUB_FJ_OUT and exits with $STUB_FJ_RC (default 0).
printf '%s' "${STUB_FJ_OUT:-}"
exit "${STUB_FJ_RC:-0}"
STUB
  chmod +x "$FT_WORK/bin/fj"
}

ft_make_tea() {
  cat >"$FT_WORK/bin/tea" <<'STUB'
#!/usr/bin/env bash
echo "tea $*" >>"$FT_WORK/calls.log"
if [ "$1 $2" = "login list" ]; then
  [ "${STUB_TEA_LOGIN:-}" = none ] && exit 0
  [ "${STUB_TEA_ROBOT:-}" = 1 ] && printf 'forgejo-mcp https://git.grey.ooo git.grey.ooo robot false\n'
  [ "${STUB_TEA_ROBOT:-}" = user ] && printf 'bot https://git.grey.ooo git.grey.ooo robot false\n'
  printf 'grey.ooo https://git.grey.ooo git.grey.ooo geusebio true\n'
  exit 0
fi
if [ "$1" = api ]; then
  shift
  method=GET data="" path=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -X) method="$2"; shift 2 ;;
      --login) shift 2 ;;
      -d) data="${2#@}"; shift 2 ;;
      *) path="$1"; shift ;;
    esac
  done
  [ "${STUB_TEA_FAIL:-}" = 1 ] && exit 1
  # STUB_TEA_FAIL_FIRST=<n>: the first <n> `api` calls of one run fail, then the calls work.
  if [ -n "${STUB_TEA_FAIL_FIRST:-}" ]; then
    count="$(cat "$FT_WORK/tea.count" 2>/dev/null || echo 0)"
    echo $((count + 1)) >"$FT_WORK/tea.count"
    [ "$count" -ge "$STUB_TEA_FAIL_FIRST" ] || exit 1
  fi
  path="${path#/}"
  path="${path#api/v1/}"
  echo "REQ $method $path $([ -n "$data" ] && jq -c . "$data")" >>"$FT_WORK/calls.log"
  # tea api exits 0 on a 404 and prints the error object.
  # STUB_TEA_404=text: an unknown route answers in plain text, as the Forgejo router does.
  # STUB_TEA_404=short: an error object with no `errors` key, as an unknown job log gives.
  if [ "${STUB_TEA_404:-}" = text ]; then
    printf '404 page not found\n'
    exit 0
  fi
  if [ "${STUB_TEA_404:-}" = short ]; then
    printf '{"message":"resource does not exist","url":"https://git.grey.ooo/api/swagger"}\n'
    exit 0
  fi
  # STUB_TEA_403=1: a token with too little scope. Forgejo answers 403 with this message, and
  # `tea api` exits 0 and prints the body. STUB_TEA_403=other gives a 403 about something else.
  if [ "${STUB_TEA_403:-}" = 1 ]; then
    printf '{"message":"token does not have at least one of required scope(s): [read:admin]","url":"https://git.grey.ooo/api/swagger"}\n'
    exit 0
  fi
  if [ "${STUB_TEA_403:-}" = other ]; then
    printf '{"message":"the database is on fire","url":"https://git.grey.ooo/api/swagger","errors":[]}\n'
    exit 0
  fi
  if [ "${STUB_TEA_404:-}" = 1 ]; then
    printf '{"message":"The target couldn'"'"'t be found.","url":"https://git.grey.ooo/api/swagger","errors":[]}\n'
    exit 0
  fi
  key="$(printf '%s' "$path" | sed -E 's#[^A-Za-z0-9]+#_#g')"
  [ "$method" = GET ] || key="${method}_$key"
  [ -f "$FT_WORK/fix/$key.json" ] || { echo "stub tea: no fixture $key" >&2; exit 1; }
  cat "$FT_WORK/fix/$key.json"
  exit 0
fi
exit 1
STUB
  chmod +x "$FT_WORK/bin/tea"
}

ft_make_curl() {
  cat >"$FT_WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >>"$FT_WORK/calls.log"
[ "${STUB_CURL_FAIL:-}" = 1 ] && exit 22
# STUB_CURL_HTTP=401: no login, so the server says a token is required. STUB_CURL_HTTP=403: a
# token with too little scope. Both exit 22 as `curl --fail` does, and print the body only when
# the call asks for `--fail-with-body`.
if [ -n "${STUB_CURL_HTTP:-}" ]; then
  case "$*" in *--fail-with-body*)
    case "$STUB_CURL_HTTP" in
      401) printf '{"message":"token is required","url":"https://git.grey.ooo/api/swagger"}\n' ;;
      403) printf '{"message":"token does not have at least one of required scope(s): [read:admin]","url":"https://git.grey.ooo/api/swagger"}\n' ;;
    esac ;;
  esac
  exit 22
fi
method=GET data="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --data) data="${2#@}"; shift 2 ;;
    -H) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
path="$(printf '%s' "$url" | sed -E 's#^https://[^/]+/api/v1/##')"
echo "REQ $method $path $([ -n "$data" ] && jq -c . "$data")" >>"$FT_WORK/calls.log"
key="$(printf '%s' "$path" | sed -E 's#[^A-Za-z0-9]+#_#g')"
[ "$method" = GET ] || key="${method}_$key"
[ -f "$FT_WORK/fix/$key.json" ] || { echo "stub curl: no fixture $key" >&2; exit 22; }
cat "$FT_WORK/fix/$key.json"
STUB
  chmod +x "$FT_WORK/bin/curl"
}

# ft_fixture <key> <json>
ft_fixture() {
  printf '%s' "$2" >"$FT_WORK/fix/$1.json"
}

# ft_run <case> <script> [args...]: run a script in the temporary repo with the stub PATH.
# Sets FT_OUT, FT_ERR, and FT_RC.
ft_run() {
  local name="$1" script="$2"
  shift 2
  : >"$FT_WORK/calls.log"
  : >"$FT_WORK/linted.log"
  rm -f "$FT_WORK/tea.count"
  FT_RC=0
  (cd "$FT_WORK/repo" && PATH="$FT_WORK/bin" "$FT_TREE/tools/forgejo/$script" "$@") \
    >"$FT_WORK/out" 2>"$FT_WORK/err" || FT_RC=$?
  FT_OUT="$(cat "$FT_WORK/out")"
  FT_ERR="$(cat "$FT_WORK/err")"
  FT_CASE="$name"
}

ft_ok() { FT_PASS=$((FT_PASS + 1)); }
ft_bad() {
  FT_FAIL=$((FT_FAIL + 1))
  echo "FAIL: ${FT_CASE:-?}: $1" >&2
}

# ft_eq <what> <got> <want>
ft_eq() {
  if [ "$2" = "$3" ]; then ft_ok; else ft_bad "$1: got [$2], want [$3]"; fi
}

# ft_has <what> <text> <fixed-string>
ft_has() {
  if grep -qF -- "$3" <<<"$2"; then ft_ok; else ft_bad "$1: [$2] lacks [$3]"; fi
}

# ft_match <what> <text> <extended-regex>
ft_match() {
  if grep -qE -- "$3" <<<"$2"; then ft_ok; else ft_bad "$1: [$2] does not match [$3]"; fi
}

# ft_lacks <what> <text> <fixed-string>
ft_lacks() {
  if grep -qF -- "$3" <<<"$2"; then ft_bad "$1: [$2] holds [$3]"; else ft_ok; fi
}

# ft_calls <tool>: how many logged stub calls started with this tool.
ft_calls() {
  grep -c "^$1 " "$FT_WORK/calls.log" || true
}

# ft_clean_output <what>: stdout holds no colour code, U+2068, U+2069, STYLE() text, or CR.
ft_clean_output() {
  if LC_ALL=C grep -q $'\033' <<<"$FT_OUT" \
    || grep -q $'\xe2\x81\xa8' <<<"$FT_OUT" \
    || grep -q $'\xe2\x81\xa9' <<<"$FT_OUT" \
    || grep -qF 'STYLE()' <<<"$FT_OUT" \
    || grep -q $'\r' <<<"$FT_OUT"; then
    ft_bad "$1: output is not clean"
  else
    ft_ok
  fi
}

# ft_claim_cases <script> <arg>...: the claim line cases for a script that sends comment text.
# The arguments are the verb and its words before `--body-file`, such as `comment 7`. A comment
# that is one exact claim line skips the lint. Every other text, even one that holds a claim line,
# gets the full lint, and a finding or a broken linter blocks it. Leaves STUB_LINT unset and the
# linter clean. Sets FT_CLAIM_FILE and FT_CLAIM_LINE for the caller.
FT_CLAIM_FILE=""
FT_CLAIM_LINE='⏳ claim host=MatthewcBookNeo session=9e4bf995-fb4c-4cd5-9bfc-013cc9bcceaf pid=13638 since=2026-10-04T12:54:41Z'
ft_claim_cases() {
  local script="$1" sent _nc_args
  shift
  FT_CLAIM_FILE="$FT_WORK/claim.txt"
  local cf="$FT_CLAIM_FILE" line="$FT_CLAIM_LINE"
  printf '%s\n' "$line" >"$cf"
  # A linter that would flag, or can't run, must not matter for an exact claim line.
  STUB_LINT=finding ft_run "claim line: sends with no linter call" "$script" "$@" --body-file "$cf"
  ft_eq "exit 0" "$FT_RC" 0
  ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""
  ft_eq "a tool ran" "$(( $(ft_calls fj) + $(ft_calls tea) + $(ft_calls curl) > 0 ))" 1
  STUB_LINT=broken ft_run "claim line: sends with a broken linter" "$script" "$@" --body-file "$cf"
  ft_eq "exit 0" "$FT_RC" 0
  ft_linter missing
  ft_run "claim line: sends with a missing linter" "$script" "$@" --body-file "$cf"
  ft_eq "exit 0" "$FT_RC" 0
  ft_linter clean
  printf '%s' "$line" >"$cf"
  ft_run "claim line: no trailing newline counts" "$script" "$@" --body-file "$cf"
  ft_eq "exit 0" "$FT_RC" 0
  ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""
  printf '%s\n' '⏳ claim host=bloop session=? pid=? since=?' >"$cf"
  ft_run "claim line: question marks count" "$script" "$@" --body-file "$cf"
  ft_eq "exit 0" "$FT_RC" 0
  ft_eq "linter never ran" "$(cat "$FT_WORK/linted.log")" ""

  # Each text below is not an exact claim line. The linter reads it. A finding gives exit 65.
  # A broken linter gives exit 69. Neither sends anything.
  sent="$line"
  _nc_args=("$@")
  # shellcheck disable=SC2317
  not_claim() {
    printf '%s' "$2" >"$cf"
    STUB_LINT=finding ft_run "not a claim line, finding: $1" "$script" "${_nc_args[@]}" --body-file "$cf"
    ft_eq "exit 65 for: $1" "$FT_RC" 65
    ft_has "linter read it for: $1" "$(cat "$FT_WORK/linted.log")" "--- lint"
    ft_eq "no tool ran for: $1" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
    STUB_LINT=broken ft_run "not a claim line, broken linter: $1" "$script" "${_nc_args[@]}" --body-file "$cf"
    ft_eq "exit 69 for: $1" "$FT_RC" 69
    ft_eq "no tool ran for: $1" "$(ft_calls fj)$(ft_calls tea)$(ft_calls curl)" "000"
  }
  not_claim "a second line of prose" "$sent"$'\nTaking this one.\n'
  not_claim "a blank line after" "$sent"$'\n\n'
  not_claim "prose before" $'Note:\n'"$sent"$'\n'
  not_claim "prose after in the line" "$sent and some prose"$'\n'
  not_claim "a fifth field" "$sent extra=1"$'\n'
  not_claim "a field with prose in it" '⏳ claim host=a session=b pid=c since=d,e'$'\n'
  not_claim "a missing field" '⏳ claim host=a session=b pid=c'$'\n'
  not_claim "no space after the emoji" '⏳claim host=a session=b pid=c since=d'$'\n'
  not_claim "a leading space" " $sent"$'\n'
  not_claim "a trailing space" "$sent "$'\n'
  not_claim "a carriage return" "$sent"$'\r\n'
  not_claim "fields out of order" '⏳ claim session=b host=a pid=c since=d'$'\n'
  not_claim "ordinary prose" 'A normal comment.'$'\n'
  rm -f "$cf"
}

# ft_read_cases <setup-fn> <script> <arg>...: the tool cases for a read script that uses the raw
# API, `tea` then `curl`, and never `fj`. <setup-fn> sets the fixtures that <arg>... needs. The
# cases: `tea` answers first, `fj` is never called, `curl` takes over when `tea` is missing, has no
# login, or fails, each forced tool works, a forced `fj` exits 69, a bogus tool exits 64, a forced
# tool that fails does not fall back, and no tool exits 69. Leaves the stubs as `fj tea curl`.
ft_read_cases() {
  local setup="$1" script="$2"
  shift 2
  ft_tools fj tea curl
  "$setup"
  ft_run "read: tea answers first" "$script" "$@"
  ft_eq "exit 0" "$FT_RC" 0
  ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
  ft_eq "fj not called" "$(ft_calls fj)" 0
  ft_eq "curl not called" "$(ft_calls curl)" 0
  ft_clean_output "read: tea output"
  ft_tools fj curl
  "$setup"
  ft_run "read: no tea" "$script" "$@"
  ft_eq "exit 0" "$FT_RC" 0
  ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
  ft_has "curl sends the netrc" "$(cat "$FT_WORK/calls.log")" "--netrc"
  ft_eq "fj not called" "$(ft_calls fj)" 0
  ft_tools tea curl
  "$setup"
  STUB_TEA_LOGIN=none ft_run "read: tea has no login" "$script" "$@"
  ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
  STUB_TEA_FAIL=1 ft_run "read: tea call fails" "$script" "$@"
  ft_eq "exit 0" "$FT_RC" 0
  ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
  ft_tools fj tea curl
  "$setup"
  FORGEJO_TOOL=curl ft_run "read: force curl" "$script" "$@"
  ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
  ft_eq "tea made no request" "$(grep -c '^tea api' "$FT_WORK/calls.log" | tr -d ' ' || true)" 0
  FORGEJO_TOOL=tea ft_run "read: force tea" "$script" "$@"
  ft_has "tool line" "$FT_ERR" "forgejo: tool=tea"
  FORGEJO_TOOL=fj ft_run "read: force fj" "$script" "$@"
  ft_eq "exit 69" "$FT_RC" 69
  ft_has "says why" "$FT_ERR" "fj cannot make this call"
  ft_eq "fj not called" "$(ft_calls fj)" 0
  FORGEJO_TOOL=bogus ft_run "read: force bogus" "$script" "$@"
  ft_eq "exit 64" "$FT_RC" 64
  STUB_TEA_FAIL=1 FORGEJO_TOOL=tea ft_run "read: forced tea fails" "$script" "$@"
  ft_eq "a forced tool does not fall back" "$FT_RC" 1
  ft_lacks "no curl tool line" "$FT_ERR" "tool=curl"
  ft_eq "curl not called" "$(ft_calls curl)" 0
  ft_tools
  ft_run "read: no tools" "$script" "$@"
  ft_eq "exit 69" "$FT_RC" 69
  ft_eq "no stdout" "$FT_OUT" ""
  ft_tools fj tea curl
  "$setup"
}

ft_summary() {
  echo "$FT_PASS passed, $FT_FAIL failed"
  [ "$FT_FAIL" -eq 0 ]
}
