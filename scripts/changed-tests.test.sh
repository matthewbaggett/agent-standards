#!/usr/bin/env bash
# Test table for scripts/changed-tests.sh. It checks the map with --list, so it runs no test.
#
# Usage: scripts/changed-tests.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/changed-tests.sh"
pass=0
fail=0

# expect <description> <expected --list output, one line each> <changed file>...
expect() {
    local desc=$1 want=$2 got
    shift 2
    got=$("$script" --list "$@")
    if [ "$got" = "$want" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$desc" "$want" "$got"
    fi
}

expect "a Markdown file maps to nothing" "" README.md docs/Topics/VCS.md
expect "a script maps to its sibling test" "hooks/vcs-guard.test.sh" hooks/vcs-guard.sh
expect "a test file maps to itself" "hooks/vcs-guard.test.sh" hooks/vcs-guard.test.sh
expect "two files with one test list it once" "hooks/vcs-guard.test.sh" hooks/vcs-guard.sh hooks/vcs-guard.test.sh
expect "a script with no test maps to nothing" "" scripts/docs-only-change.sh scripts/check-secrets.sh
expect "the pre-push hook maps to its test" "git-hooks/pre-push.test.sh" git-hooks/pre-push
expect "the installer maps to both install tests" \
    "bin/install.test.sh
hooks/check-wiring.test.sh" bin/install.sh
expect "the host lib maps to the git script test" "tools/forgejo/vcs-git.test.sh" tools/forgejo/vcs-host.sh
expect "a git wrapper maps to the wrapper test" "tools/forgejo/vcs-bin-wrappers.test.sh" tools/forgejo/vcs-push.sh
expect "the commit script maps to its own test and the wrapper test" $'tools/forgejo/vcs-commit.test.sh\ntools/forgejo/vcs-bin-wrappers.test.sh' tools/forgejo/vcs-commit.sh
expect "a Go file maps to go test" "go test ./... (in tools/)" tools/agent-tools/main.go

lib=$("$script" --list tools/forgejo/forgejo-lib.sh | grep -c '^tools/forgejo/.*\.test\.sh$')
all=$(find "$here/../tools/forgejo" -name '*.test.sh' | wc -l | tr -d ' ')
if [ "$lib" = "$all" ]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    echo "FAIL the forgejo library maps to $lib tests, not all $all"
fi

echo "changed-tests.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
