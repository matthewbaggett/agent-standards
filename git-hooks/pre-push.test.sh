#!/usr/bin/env bash
# Test for git-hooks/pre-push. It builds a scratch repository and feeds the hook a push range
# on standard input, the way git does. Stub tools stand in for php, shellcheck, and
# markdownlint-cli2, so each one can pass or fail on demand. The attribution check is the
# real one. Run it from anywhere:  git-hooks/pre-push.test.sh
#
# Each case checks the hook's exit status and one line of its output.
# The stub scripts are literal text, so the single quotes around ${...} are on purpose.
# shellcheck disable=SC2016
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/pre-push"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
expect() { # <label> <status 0|1: 0 = the case held>
    if [ "$2" -eq 0 ]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}

# A PATH that holds only the plain tools the hook needs. A tool a case needs gets a stub.
BASE="$TMP/base"
mkdir -p "$BASE"
for t in bash env git grep sed cat dirname tr mktemp awk; do
    src=$(command -v "$t") || continue
    ln -s "$src" "$BASE/$t"
done

stub() { # <dir> <name> <status var>
    printf '#!/bin/sh\necho "stub %s finding"\nexit "${%s:-0}"\n' "$2" "$3" >"$1/$2"
    chmod +x "$1/$2"
}

TOOLS="$TMP/tools" # php, shellcheck, markdownlint-cli2
mkdir -p "$TOOLS"
stub "$TOOLS" php STUB_PHP
stub "$TOOLS" shellcheck STUB_SHELLCHECK
stub "$TOOLS" markdownlint-cli2 STUB_MDLINT
stub "$TOOLS" vale STUB_VALE # the hook only checks that vale is here
# markdownlint output only counts when a line holds the word error.
printf '#!/bin/sh\necho "doc.md:1 MD001 error stub"\nexit "${STUB_MDLINT:-0}"\n' >"$TOOLS/markdownlint-cli2"

R="$TMP/repo"
git init -q -b main "$R"
git -C "$R" config user.name test
git -C "$R" config user.email test@example.com
mkdir -p "$R/bin"
printf '<?php\n' >"$R/bin/lint-prose-quality.php"
chmod +x "$R/bin/lint-prose-quality.php"
echo base >"$R/README.txt"
git -C "$R" add -A
git -C "$R" commit -q -m "Add the base"
BASE_SHA=$(git -C "$R" rev-parse HEAD)

# A commit that changes one Markdown file and one shell script.
echo '# doc' >"$R/doc.md"
printf '#!/bin/sh\ntrue\n' >"$R/a.sh"
git -C "$R" add -A
git -C "$R" commit -q -m "Add a doc and a script"
HEAD_SHA=$(git -C "$R" rev-parse HEAD)

# run <tools dir or ""> [VAR=value ...] -- runs the hook on the push of HEAD over the base.
OUT="$TMP/out"
run() {
    local tools=$1
    shift
    local p="$BASE"
    [ -z "$tools" ] || p="$tools:$BASE"
    (
        cd "$R" || exit 99
        env PATH="$p" "$@" bash "$HOOK" \
            <<<"refs/heads/fix/x $HEAD_SHA refs/heads/fix/x $BASE_SHA" >"$OUT" 2>&1
    )
}
saw() { grep -qF -- "$1" "$OUT"; }
exited() { [ "$rc" -eq "$1" ]; }

run "$TOOLS"
rc=$?
exited 0; expect "clean push exits 0" $?
! saw BLOCKED; expect "clean push prints no BLOCKED line" $?

run "$TOOLS" STUB_PHP=1
rc=$?
[ "$rc" -eq 1 ] && saw "BLOCKED by the prose quality lint" && saw "stub php finding"
expect "a prose finding blocks and prints the finding" $?

run "$TOOLS" STUB_PHP=2
rc=$?
exited 0; expect "a prose lint crash (status 2) doesn't block" $?

run "$TOOLS" STUB_MDLINT=1
rc=$?
[ "$rc" -eq 1 ] && saw "BLOCKED by markdownlint" && saw "MD001"
expect "a markdownlint finding blocks" $?

run "$TOOLS" STUB_SHELLCHECK=1
rc=$?
[ "$rc" -eq 1 ] && saw "BLOCKED by shellcheck" && saw "stub shellcheck finding"
expect "a shellcheck finding blocks" $?

run "$TOOLS" STUB_PHP=1 STUB_SHELLCHECK=1
rc=$?
[ "$rc" -eq 1 ] && saw "push blocked by: the prose quality lint, shellcheck"
expect "two findings print together, and the summary names both checks" $?

# The attribution check. The pattern is split here so this file holds no trailer text.
trailer="Co-Authored-By: ""Claude <noreply@example.com>"
echo more >>"$R/README.txt"
git -C "$R" add -A
git -C "$R" commit -q -m "Change a thing" -m "$trailer"
HEAD_SHA=$(git -C "$R" rev-parse HEAD)
run "$TOOLS"
rc=$?
[ "$rc" -eq 1 ] && saw "BLOCKED by the attribution check"
expect "an AI-attribution trailer blocks" $?

# Missing tools. The attribution commit stays out of range for these cases.
HEAD_SHA=$(git -C "$R" rev-parse HEAD~1)

run ""
rc=$?
[ "$rc" -eq 1 ] && saw "MISSING TOOL: php" && saw "MISSING TOOL: vale" \
    && saw "MISSING TOOL: markdownlint-cli2" && saw "MISSING TOOL: shellcheck" \
    && saw "push blocked by: missing php"
expect "every tool missing blocks and names each tool" $?
grep -c 'MISSING TOOL: shellcheck' "$OUT" | grep -qx 1
expect "the missing shellcheck prints exactly one line" "${PIPESTATUS[1]}"

# without <tool> -- a tools directory that holds every stub except <tool>.
without() {
    rm -rf "$TMP/w-$1"
    mkdir -p "$TMP/w-$1"
    for f in "$TOOLS"/*; do
        [ "$(basename "$f")" = "$1" ] || ln -s "$f" "$TMP/w-$1/"
    done
}

for t in vale php markdownlint-cli2 shellcheck; do
    without "$t"
    run "$TMP/w-$t"
    rc=$?
    [ "$rc" -eq 1 ] && saw "MISSING TOOL: $t. Install it with:" && saw "push blocked by: missing $t"
    expect "a missing $t blocks, names the tool, and says how to install it" $?
done

# A tool counts as needed only when the push holds a file it checks.
git -C "$R" checkout -q -b onlytxt "$BASE_SHA"
echo more >>"$R/README.txt"
git -C "$R" commit -q -am "Change the text file"
HEAD_SHA=$(git -C "$R" rev-parse HEAD)
BASE_SHA_SAVE=$BASE_SHA
BASE_SHA=$(git -C "$R" rev-parse HEAD~1)
run "$TMP/w-shellcheck"
rc=$?
exited 0; expect "a missing shellcheck doesn't block a push with no shell file" $?
BASE_SHA=$BASE_SHA_SAVE

# A project holds the installed links bin/forgejo-package.sh and bin/vcs-package.sh. Shellcheck
# can't follow their `source` paths, so a push that changes only links runs no shellcheck, and a
# push that changes a link and a real script checks only the real script.
git -C "$R" checkout -q -b links "$BASE_SHA"
mkdir -p "$R/bin" "$R/.claude/agent-standards/tools/forgejo"
for n in forgejo-package vcs-package; do
    printf '#!/bin/sh\ntrue\n' >"$R/.claude/agent-standards/tools/forgejo/$n.sh"
    ln -s "../.claude/agent-standards/tools/forgejo/$n.sh" "$R/bin/$n.sh"
done
git -C "$R" add -A bin
git -C "$R" commit -q -m "Link the package scripts"
HEAD_SHA=$(git -C "$R" rev-parse HEAD)
BASE_SHA=$BASE_SHA_SAVE
run "$TOOLS" STUB_SHELLCHECK=1
rc=$?
exited 0 && ! saw BLOCKED; expect "a push of only linked scripts runs no shellcheck" $?
run "$TMP/w-shellcheck"
rc=$?
exited 0; expect "a missing shellcheck doesn't block a push of only linked scripts" $?

printf '#!/bin/sh\ntrue\n' >"$R/bin/real.sh"
git -C "$R" add -A bin
git -C "$R" commit -q -m "Add a real script"
HEAD_SHA=$(git -C "$R" rev-parse HEAD)
run "$TOOLS" STUB_SHELLCHECK=1
rc=$?
[ "$rc" -eq 1 ] && saw "BLOCKED by shellcheck"
expect "a real script next to the links still gets shellcheck" $?

echo
echo "pre-push.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
