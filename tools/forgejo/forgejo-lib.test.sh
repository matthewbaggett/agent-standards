#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-lib.sh: forgejo_clean, forgejo_resolve_repo,
# forgejo_pick, and forgejo_tool_line. Each script has its own test for the rest.
#
# Usage: tools/forgejo/forgejo-lib.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
# shellcheck source=tools/forgejo/forgejo-lib.sh
. "$FT_HERE/forgejo-lib.sh"

# --- forgejo_clean -----------------------------------------------------------------
FT_CASE="forgejo_clean"
got="$(printf '\033[1;31mred\033[0m \xe2\x81\xa8bidi\xe2\x81\xa9 STYLE()plain\n' | forgejo_clean)"
ft_eq "strips colour, bidi, and STYLE()" "$got" "red bidi plain"

# --- forgejo_field -----------------------------------------------------------------
FT_CASE="forgejo_field"
got="$(printf 'a\tb\nc\rd' | forgejo_field)"
ft_eq "tab, newline, and CR become spaces" "$got" "a b c d"

# --- forgejo_resolve_repo -------------------------------------------------------------
# Run in a subshell, because the function exits on an error.
resolve() {
  (
    cd "$FT_WORK/repo"
    git remote set-url origin "$1"
    FORGEJO_HOST=""
    forgejo_resolve_repo "${2:-}"
    printf '%s %s' "$FORGEJO_HOST" "$FORGEJO_REPO"
  )
}
FT_CASE="forgejo_resolve_repo"
ft_eq "https remote" "$(resolve 'https://git.grey.ooo/Grey.ooo/agent-standards.git')" "git.grey.ooo Grey.ooo/agent-standards"
ft_eq "https remote with a user" "$(resolve 'https://me@git.grey.ooo/o/r')" "git.grey.ooo o/r"
ft_eq "scp-style remote" "$(resolve 'git@git.grey.ooo:o/r.git')" "git.grey.ooo o/r"
ft_eq "ssh remote with a port" "$(resolve 'ssh://git@git.grey.ooo:2222/o/r.git')" "git.grey.ooo o/r"
ft_eq "--repo overrides the repo, not the host" "$(resolve 'https://git.grey.ooo/o/r.git' 'x/y')" "git.grey.ooo x/y"
rc=0
resolve 'https://git.grey.ooo/o/r.git' 'not-a-repo' >/dev/null 2>&1 || rc=$?
ft_eq "bad --repo exits 64" "$rc" 64

# --- forgejo_pick ----------------------------------------------------------------------
pick() {
  (
    cd "$FT_WORK/repo"
    PATH="$FT_WORK/bin"
    FORGEJO_HOST="$FT_HOST"
    forgejo_pick "$@"
    printf '%s' "$FORGEJO_PICKED"
  )
}
FT_CASE="forgejo_pick"
ft_tools fj tea curl
ft_eq "first covered tool wins" "$(pick fj tea curl)" "fj"
ft_eq "skips a tool the task doesn't cover" "$(pick tea curl)" "tea"
ft_eq "FORGEJO_TOOL forces a covered tool" "$(FORGEJO_TOOL=curl pick fj tea curl)" "curl"
rc=0
FORGEJO_TOOL=fj pick tea curl >/dev/null 2>&1 || rc=$?
ft_eq "a forced tool the task doesn't cover exits 69" "$rc" 69
ft_tools tea curl
ft_eq "skips a tool that isn't installed" "$(pick fj tea curl)" "tea"
ft_tools fj tea curl
ft_eq "skips a tool with no login" "$(STUB_FJ_LOGIN=none pick fj tea curl)" "tea"
ft_tools
rc=0
pick fj tea curl >/dev/null 2>&1 || rc=$?
ft_eq "no tool exits 69" "$rc" 69

# --- forgejo_is_claim_line -----------------------------------------------------------
FT_CASE="forgejo_is_claim_line"
is_claim() { printf "%s" "$1" >"$FT_WORK/c.txt"; forgejo_is_claim_line "$FT_WORK/c.txt" && echo yes || echo no; }
ft_eq "an exact claim line" "$(is_claim "$FT_CLAIM_LINE")" yes
ft_eq "with one trailing newline" "$(is_claim "$FT_CLAIM_LINE"$'\n')" yes
ft_eq "with two trailing newlines" "$(is_claim "$FT_CLAIM_LINE"$'\n\n')" no
ft_eq "with a second line" "$(is_claim "$FT_CLAIM_LINE"$'\nmore')" no
ft_eq "an empty file" "$(is_claim "")" no
ft_eq "a missing file" "$(forgejo_is_claim_line "$FT_WORK/none.txt" && echo yes || echo no)" no

# --- forgejo_tool_line ------------------------------------------------------------------
FT_CASE="forgejo_tool_line"
ft_eq "names the tool on stderr" "$(forgejo_tool_line tea 2>&1 >/dev/null)" "forgejo: tool=tea"

ft_summary
