#!/usr/bin/env bash
# Keep a web session for the host, so vcs-board.sh can use the project board routes.
#
# Answers: how does a script reach a route that takes a session cookie and refuses a token?
# Forgejo has no API for project boards. The board routes sit in the session-only auth group
# of routers/web/web.go. Since Forgejo 16 they check the Origin and Sec-Fetch-Site headers
# (crossOriginProtection) and no longer check a CSRF token. A plain `curl` sends neither header,
# so a session cookie is all that a board call needs. See docs/Topics/Story-Boards.md.
#
# The cookie jar lives at ${FORGEJO_SESSION_JAR:-~/.config/forgejo/session.<host>.jar}, mode 600.
# The password never goes on a command line. `login` reads it from FORGEJO_PASSWORD, or asks for
# it with no echo. A login that needs a two-factor code is not supported: use `import`.
#
# Output: `ok` on success.
#
# Usage: vcs-session.sh login [--user <name>] [--repo owner/name]
#        vcs-session.sh import [--repo owner/name]     (reads the i_like_gitea value on stdin)
#        vcs-session.sh status [--repo owner/name]
#        vcs-session.sh logout [--repo owner/name]
# Exit 0  = done.
# Exit 1  = the call failed or the login was refused.
# Exit 64 = usage error.
# Exit 77 = there is no session, or the server no longer accepts it. Run `login` again.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-lib.sh
# shellcheck disable=SC1091
. "$here/vcs-lib.sh"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"
case "${1:-}" in login | import | status | logout) vcs_deprecated "vcs-session.sh" session "$1" ;; *) vcs_deprecated "vcs-session.sh" session ;; esac

usage() {
  sed -n 's/^# Usage: /usage: /p; s/^#        /       /p' "${BASH_SOURCE[0]}" >&2
  exit "$FORGEJO_EX_USAGE"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
case "$verb" in login | import | status | logout) ;; *) usage ;; esac

repo=""
user="${FORGEJO_USER:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
    --user) [ "$verb" = login ] && [ $# -ge 2 ] || usage; user="$2"; shift 2 ;;
    *) usage ;;
  esac
done

command -v curl >/dev/null 2>&1 || forgejo_die "$FORGEJO_EX_NOTOOL" "curl is not installed"
forgejo_resolve_repo "$repo"
base="$(forgejo_url_base)"
jar="${FORGEJO_SESSION_JAR:-$HOME/.config/forgejo/session.$FORGEJO_HOST.jar}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

save_jar() {
  mkdir -p "$(dirname "$jar")"
  chmod 700 "$(dirname "$jar")" 2>/dev/null || true
  umask 077
  cp "$1" "$jar"
  chmod 600 "$jar"
}

case "$verb" in
  logout)
    rm -f "$jar"
    echo ok
    ;;
  status)
    [ -s "$jar" ] || forgejo_die "$FORGEJO_EX_DENIED" "no session for $FORGEJO_HOST. Run: vcs-session.sh login"
    code="$(curl -s -b "$jar" -o "$tmp/settings.html" -w '%{http_code}' "$base/user/settings" || true)"
    [ "$code" = 200 ] || forgejo_die "$FORGEJO_EX_DENIED" "the session for $FORGEJO_HOST is not accepted (HTTP $code). Run: vcs-session.sh login"
    echo ok
    ;;
  import)
    value="$(cat)"
    value="${value//[$'\r\n ']/}"
    [ -n "$value" ] || forgejo_die "$FORGEJO_EX_USAGE" "give the i_like_gitea cookie value on stdin"
    # Netscape jar line: domain, subdomains, path, secure, expiry (0 = session), name, value.
    printf '%s\tFALSE\t/\tTRUE\t0\ti_like_gitea\t%s\n' "$FORGEJO_HOST" "$value" >"$tmp/jar"
    code="$(curl -s -b "$tmp/jar" -o /dev/null -w '%{http_code}' "$base/user/settings" || true)"
    [ "$code" = 200 ] || forgejo_die "$FORGEJO_EX_FAIL" "the server did not accept that cookie (HTTP $code)"
    save_jar "$tmp/jar"
    echo ok
    ;;
  login)
    if [ -z "$user" ]; then
      [ -t 0 ] || forgejo_die "$FORGEJO_EX_USAGE" "give --user, or set FORGEJO_USER"
      read -rp "user name for $FORGEJO_HOST: " user
    fi
    pass="${FORGEJO_PASSWORD:-}"
    if [ -z "$pass" ]; then
      [ -t 0 ] || forgejo_die "$FORGEJO_EX_USAGE" "set FORGEJO_PASSWORD, or run this at a terminal"
      read -rsp "password for $user: " pass
      echo >&2
    fi
    umask 077
    printf '%s' "$pass" >"$tmp/pass"
    unset pass
    : >"$tmp/jar"
    # The login route needs no token: it is a sign-out-required route, which skips the check.
    code="$(curl -s -c "$tmp/jar" -b "$tmp/jar" -o "$tmp/login.html" -w '%{http_code} %{redirect_url}' \
      --data-urlencode "user_name=$user" --data-urlencode "password@$tmp/pass" \
      "$base/user/login" || true)"
    rm -f "$tmp/pass"
    case "$code" in
      "303 "*"/user/two_factor"* | "303 "*"/user/webauthn"*)
        forgejo_die "$FORGEJO_EX_FAIL" "this account needs a second factor. Copy i_like_gitea from a browser, then run: vcs-session.sh import" ;;
      "303 "*) ;;
      *) forgejo_die "$FORGEJO_EX_FAIL" "the login was refused (HTTP ${code%% *}). Check the user name and password" ;;
    esac
    grep -q 'i_like_gitea' "$tmp/jar" || forgejo_die "$FORGEJO_EX_FAIL" "the server set no session cookie"
    code="$(curl -s -b "$tmp/jar" -o /dev/null -w '%{http_code}' "$base/user/settings" || true)"
    [ "$code" = 200 ] || forgejo_die "$FORGEJO_EX_FAIL" "the new session is not accepted (HTTP $code)"
    save_jar "$tmp/jar"
    echo ok
    ;;
esac
