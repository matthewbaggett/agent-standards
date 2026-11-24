#!/usr/bin/env bash
# Test for vcs-host.sh, the lib that reads the `origin` address and names the host.
# vcs-commit.sh, vcs-push.sh, vcs-branch.sh, vcs-merge.sh, and vcs-rebase.sh are thin wrappers
# of the vcs binary now. Their test is vcs-bin-wrappers.test.sh. The cases of their checks live
# in pkg/cli/gitverbs_real_test.go in packages/vcs.
# Run it from anywhere:  tools/forgejo/vcs-git.test.sh
#
# Needs git and bash. Exit 0 when every case passes.
# The `A && ok || bad` lines are on purpose: ok and bad always succeed.
# shellcheck disable=SC2015
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_COMMON_DIR
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

TREE="$TMP/tree"
mkdir -p "$TREE/tools/forgejo"
cp "$HERE"/forgejo-lib.sh "$HERE"/vcs-host.sh "$TREE/tools/forgejo/"
S="$TREE/tools/forgejo"

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '     %s\n' "$2"; return 0; }

# new_repo <name> <origin url>: a repository on main with one commit. It prints the path.
new_repo() {
  local d="$TMP/$1"
  git init -q -b main "$d"
  git -C "$d" remote add origin "$2"
  printf 'one\n' >"$d/file.txt"
  git -C "$d" add -A
  git -C "$d" commit -q -m "Start the repo"
  printf '%s\n' "$d"
}

GH="$(new_repo gh https://github.com/acme/widgets.git)"
FG="$(new_repo fg https://git.grey.ooo/Grey.ooo/widgets.git)"

# --- the host ----------------------------------------------------------------
host_of() {  # <url>
  local d="$TMP/h"
  rm -rf "$d"
  git init -q -b main "$d"
  git -C "$d" remote add origin "$1"
  (cd "$d" && bash -c '. "$1"; vcs_host' _ "$S/vcs-host.sh")
}
for u in https://github.com/a/b.git git@github.com:a/b.git ssh://git@github.com/a/b.git https://user@github.com/a/b https://GitHub.com/a/b; do
  [ "$(host_of "$u")" = github ] && ok || bad "host: $u is not github"
done
for u in https://git.grey.ooo/a/b.git git@git.grey.ooo:a/b.git ssh://git@git.example.org:2222/a/b.git https://github.com.example.org/a/b.git https://example.com/github.com/b.git; do
  [ "$(host_of "$u")" = forgejo ] && ok || bad "host: $u is not forgejo"
done
parts="$(cd "$GH" && bash -c '. "$1"; vcs_remote_parts' _ "$S/vcs-host.sh")"
[ "$parts" = "github.com acme widgets" ] && ok || bad "remote parts of the github repo: $parts"
parts="$(cd "$FG" && bash -c '. "$1"; vcs_remote_parts' _ "$S/vcs-host.sh")"
[ "$parts" = "git.grey.ooo Grey.ooo widgets" ] && ok || bad "remote parts of the forgejo repo: $parts"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
