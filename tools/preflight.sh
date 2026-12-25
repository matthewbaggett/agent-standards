#!/usr/bin/env bash
# Preflight for the tools of tools/forgejo/. It lists every fault in one pass.
#
#   tools/preflight.sh
#
# Faults, one line each on stdout:
#   - a missing tool: jq, fj, or tea, with the install command for this host
#   - no login: fj and tea are both without a login (`fj auth list`, `tea login list`)
#
# With `vcs` on PATH, only jq counts. `vcs` is the forge tool of that host, and the host can
# refuse fj and tea. hooks/vcs-awareness.sh checks the sign-in of `vcs`.
#
# It prints nothing and exits 0 when the tools are fine. It exits 1 when it printed a fault.
# The SessionStart hook hooks/check-wiring.sh calls it and folds the lines into its list.
# docs/Topics/Forgejo-Scripts.md, section "Preflight", names the checks.
#
# PREFLIGHT_PKG=brew|apt|dnf|apk|other forces the host kind. A test uses it.
set -uo pipefail

faults=0
fault() {
    printf '%s\n' "$1"
    faults=$((faults + 1))
}

host_kind() {
    if [ -n "${PREFLIGHT_PKG:-}" ]; then
        printf '%s' "$PREFLIGHT_PKG"
    elif [ "$(uname -s)" = Darwin ]; then
        printf brew
    elif command -v apt-get >/dev/null 2>&1; then
        printf apt
    elif command -v dnf >/dev/null 2>&1; then
        printf dnf
    elif command -v apk >/dev/null 2>&1; then
        printf apk
    else
        printf other
    fi
}

# install_cmd <tool>: the command that installs the tool on this host.
install_cmd() {
    local kind
    kind=$(host_kind)
    case "$1:$kind" in
        jq:brew) echo "brew install jq" ;;
        jq:apt) echo "sudo apt-get install jq" ;;
        jq:dnf) echo "sudo dnf install jq" ;;
        jq:apk) echo "apk add jq" ;;
        jq:*) echo "install jq from https://jqlang.org/download/" ;;
        fj:brew) echo "brew install forgejo-cli" ;;
        fj:*) echo "cargo install forgejo-cli" ;;
        tea:brew) echo "brew install tea" ;;
        tea:*) echo "go install code.gitea.io/tea@latest" ;;
    esac
}

have_login() {  # <tool> <list command...>: true when the command prints a login row
    local tool=$1
    shift
    command -v "$tool" >/dev/null 2>&1 || return 1
    "$@" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -qvEi '^[[:space:]]*$|no (logins|accounts)'
}

need() {  # <tool>: a fault when the tool is absent
    command -v "$1" >/dev/null 2>&1 ||
        fault "$1 is not installed. Run: $(install_cmd "$1")"
}

need jq

if command -v vcs >/dev/null 2>&1; then
    [ "$faults" -eq 0 ]
    exit
fi

need fj
need tea

fj_login=0
tea_login=0
have_login fj fj auth list && fj_login=1
have_login tea tea login list -o simple && tea_login=1
if [ "$fj_login" -eq 0 ] && [ "$tea_login" -eq 0 ]; then
    # With both tools missing, the missing-tool lines above already say what to do.
    if command -v fj >/dev/null 2>&1 || command -v tea >/dev/null 2>&1; then
        fault "neither fj nor tea holds a login. Run: fj auth login, or: tea login add. The tools of tools/forgejo/ then fall back to curl --netrc"
    fi
fi

[ "$faults" -eq 0 ]
