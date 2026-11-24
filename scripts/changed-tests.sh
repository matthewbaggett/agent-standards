#!/usr/bin/env bash
# Run the unit tests that cover a list of changed files. hk's pre-push step calls this with the
# files the push changes. Run it by hand the same way:
#
#   scripts/changed-tests.sh path/one path/two
#   scripts/changed-tests.sh --list path/one     print the tests, run none
#
# The map has two parts. A file with a sibling `<name>.test.sh`, and a test file itself, map to
# that test. The `case` below holds the rest: a shared library maps to every test that sources
# it, and a script with its test elsewhere maps to that test. A file with no test, such as a
# Markdown file, maps to nothing and costs nothing.
#
# A change under tools/ to Go code runs `go test ./...` in tools/. That run needs Go and Vale.
# A missing tool fails the run, as it does in pre-push.
#
# Exit 0 = every mapped test passed, or none mapped. 1 = a test failed. 2 = a missing tool.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

LIST=0
if [ "${1:-}" = "--list" ]; then
    LIST=1
    shift
fi

tests=()
want_go=0

add() { # <test script>
    local t
    [ -f "$1" ] || return 0
    for t in "${tests[@]:-}"; do [ "$t" = "$1" ] && return 0; done
    tests+=("$1")
}

for f in "$@"; do
    case $f in
        *.test.sh) add "$f"; continue ;;
    esac
    sibling="${f%.sh}.test.sh"
    [ "$sibling" != "${f}.test.sh" ] && add "$sibling"

    case $f in
        tools/forgejo/vcs-lib.sh | tools/forgejo/vcs-test-lib.sh | tools/forgejo/forgejo-lib.sh | tools/forgejo/forgejo-test-lib.sh)
            for t in tools/forgejo/*.test.sh; do add "$t"; done ;;
        tools/forgejo/vcs-host.sh)
            add tools/forgejo/vcs-git.test.sh ;;
        tools/forgejo/vcs-branch.sh | tools/forgejo/vcs-merge.sh | tools/forgejo/vcs-rebase.sh | tools/forgejo/vcs-commit.sh | tools/forgejo/vcs-push.sh) add tools/forgejo/vcs-bin-wrappers.test.sh ;;
        tools/forgejo/vcs-session.sh | tools/forgejo/forgejo-session.sh) add tools/forgejo/vcs-lib.test.sh ;;
        bin/watch-pr.sh) add tools/forgejo/vcs-bin-wrappers.test.sh ;;
        bin/install.sh | templates/*.json | hooks/tasklist-hooks.settings.json | hooks/check-wiring.sh)
            add bin/install.test.sh
            add hooks/check-wiring.test.sh ;;
        git-hooks/pre-push | scripts/check-commit-attribution.sh)
            add git-hooks/pre-push.test.sh ;;
        scripts/lib-attribution-pattern.sh)
            add git-hooks/pre-push.test.sh
            add scripts/tracker-prose.test.sh ;;
        bin/worktree-*.sh | tools/worktree-fleet/*) add bin/worktree-scripts.test.sh ;;
        skills/issue-triage/story-board-check.js | scripts/story-board-check.test.js)
            add scripts/story-board-check.test.sh ;;
        skills/workteam/* | commands/workteam.md | docs/Topics/Meta-Project-Workteam.md)
            add scripts/workteam.test.sh ;;
        bin/heal-main.sh | bin/refresh-main.sh | bin/reap-stacks.sh | bin/headroom.sh | bin/stop-stack.sh)
            add bin/session-scripts.test.sh ;;
        scripts/tracker-prose-*.sh | scripts/check-text-attribution.sh)
            add scripts/tracker-prose.test.sh ;;
        tools/svg/* | bin/lint-svg.sh) add tools/svg/lint-svg.test.sh ;;
        tools/vale/* | bin/lint-prose-quality.php | .vale.ini)
            add tools/vale/lint-prose-quality.baseline.test.sh
            add tools/vale/lint-prose.test.sh ;;
    esac

    case $f in
        tools/*.go | tools/go.mod | tools/go.sum | tools/vale/styles/*) want_go=1 ;;
    esac
done

if [ "$LIST" -eq 1 ]; then
    [ "${#tests[@]}" -gt 0 ] && printf '%s\n' "${tests[@]}"
    [ "$want_go" -eq 1 ] && echo "go test ./... (in tools/)"
    exit 0
fi

failed=()

for t in "${tests[@]:-}"; do
    [ -n "$t" ] || continue
    echo "changed-tests: $t"
    "./$t" || failed+=("$t")
done

if [ "$want_go" -eq 1 ]; then
    if ! command -v go >/dev/null 2>&1; then
        echo "changed-tests: MISSING TOOL: go. Install it with: mise install" >&2
        exit 2
    fi
    echo "changed-tests: go test ./... (in tools/)"
    (cd tools && go test ./...) || failed+=("go test ./...")
fi

if [ "${#failed[@]}" -gt 0 ]; then
    printf 'changed-tests: FAILED: %s\n' "${failed[@]}" >&2
    exit 1
fi
[ "${#tests[@]}" -eq 0 ] && [ "$want_go" -eq 0 ] && echo "changed-tests: no test covers these files"
exit 0
