#!/usr/bin/env bash
# Test for bin/check-git-hooks.sh. Each case builds a throwaway repo. Run from anywhere:
#   bin/check-git-hooks.test.sh
set -uo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
C=$REPO/bin/check-git-hooks.sh
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
unset HK HK_SKIP_HOOK

pass=0 fail=0
check() { # <name> <want-exit> <cmd...>
    local name=$1 want=$2
    shift 2
    "$@" >/dev/null 2>&1
    local got=$?
    if [ "$got" -eq "$want" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $name (exit $got, want $want)"; fi
}

new_repo() { rm -rf "$TMP/r"; git init -q "$TMP/r"; }
shim() { printf '#!/bin/sh\nexec hk run %s "$@"\n' "$1" >"$TMP/r/.git/hooks/$1"; chmod +x "$TMP/r/.git/hooks/$1"; }

# A fake `hk` on PATH, with no mise, so the start check is deterministic.
mkdir -p "$TMP/bin"
printf '#!/bin/sh\nexit 0\n' >"$TMP/bin/hk"
chmod +x "$TMP/bin/hk"
export PATH_NO_MISE="$TMP/bin:/usr/bin:/bin"

new_repo
check "no hooks fails" 1 "$C" --dir "$TMP/r"

new_repo; shim pre-commit
check "only pre-commit fails" 1 "$C" --dir "$TMP/r"

new_repo; shim pre-commit; shim pre-push
check "both hk shims pass" 0 env PATH="$PATH_NO_MISE" "$C" --dir "$TMP/r"
check "HK=0 fails" 1 env PATH="$PATH_NO_MISE" HK=0 "$C" --dir "$TMP/r"
check "HK_SKIP_HOOK fails" 1 env PATH="$PATH_NO_MISE" HK_SKIP_HOOK=pre-push "$C" --dir "$TMP/r"

chmod -x "$TMP/r/.git/hooks/pre-push"
check "non-executable hook fails" 1 env PATH="$PATH_NO_MISE" "$C" --dir "$TMP/r"

new_repo; shim pre-commit; shim pre-push
check "no hk on PATH fails" 1 env PATH="/usr/bin:/bin" "$C" --dir "$TMP/r"

new_repo
printf '#!/bin/sh\nexit 0\n' >"$TMP/r/.git/hooks/pre-commit"; cp "$TMP/r/.git/hooks/pre-commit" "$TMP/r/.git/hooks/pre-push"
chmod +x "$TMP/r/.git/hooks/pre-commit" "$TMP/r/.git/hooks/pre-push"
check "a foreign hook fails" 1 "$C" --dir "$TMP/r"

check "bad dir is a usage error" 64 "$C" --dir "$TMP/none"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
