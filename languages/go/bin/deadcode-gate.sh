#!/usr/bin/env bash
# Dead-code gate for a Go application.
#
# Runs golang.org/x/tools/cmd/deadcode, which finds each function that no main
# package can reach. deadcode itself exits 0 when it finds dead code, so it
# can't gate a build on its own. This script compares its findings with a
# baseline file and fails on any difference:
#
#   - A function the baseline doesn't list is new dead code. Delete it, or
#     make it reachable.
#   - A baseline entry that deadcode no longer reports is stale. Run with
#     --update so the baseline gets smaller and never hides new dead code.
#
# Each baseline line is "<import path> <function name>". It holds no line
# number, so an edit above a function doesn't change the baseline. A line can
# end with "# <reason>" to say why the function stays. --update keeps that
# reason for each entry that is still dead.
#
# Usage:
#   bin/deadcode-gate.sh [--update] [<deadcode flags and packages>]
#
# The packages default to ./... when no argument names a package. Pass -test to
# count test binaries as roots. Give a flag and its value as one argument
# (-tags=foo, not -tags foo), so the value doesn't count as a package.
#
# Set GOOS and GOARCH to check another target. The script builds deadcode
# for the host, then runs it with the target's GOOS and GOARCH.
#
# Environment:
#   DEADCODE_BASELINE  The baseline file. Default: deadcode.baseline
#   DEADCODE_VERSION   The golang.org/x/tools version. Default: v0.50.0
set -euo pipefail

baseline="${DEADCODE_BASELINE:-deadcode.baseline}"
version="${DEADCODE_VERSION:-v0.50.0}"

update=0
if [[ "${1:-}" == "--update" ]]; then
    update=1
    shift
fi
has_package=0
for arg in "$@"; do
    [[ "$arg" == -* ]] || has_package=1
done
if ((has_package == 0)); then
    set -- "$@" ./...
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# An empty GOOS and GOARCH build for the host. A target GOOS here would build
# a deadcode binary that the host can't run.
GOOS='' GOARCH='' GOBIN="$work" \
    go install "golang.org/x/tools/cmd/deadcode@${version}"

# shellcheck disable=SC2016 # The dollar signs are Go template syntax, not shell.
"$work/deadcode" \
    -f '{{range .Funcs}}{{$.Path}} {{.Name}}{{"\n"}}{{end}}' "$@" \
    | LC_ALL=C sort -u >"$work/current"

if [[ -f "$baseline" ]]; then
    cp "$baseline" "$work/old"
else
    : >"$work/old"
fi

# The baseline entries, with each "# <reason>" and each blank line removed.
sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$work/old" \
    | LC_ALL=C sort -u >"$work/baseline"

if ((update)); then
    # Keep the reason from the old baseline for each entry that is still dead.
    # Test FILENAME, not NR == FNR: that test is also true for every line of
    # the second file when the first file is empty.
    awk 'FILENAME == ARGV[1] {
             key = $0
             sub(/[[:space:]]*#.*$/, "", key)
             if (key != "") { line[key] = $0 }
             next
         }
         { print (($0 in line) ? line[$0] : $0) }' \
        "$work/old" "$work/current" >"$baseline"
    echo "deadcode-gate: wrote $(wc -l <"$baseline" | tr -d ' ') entries to $baseline"
    exit 0
fi

LC_ALL=C comm -13 "$work/baseline" "$work/current" >"$work/new"
LC_ALL=C comm -23 "$work/baseline" "$work/current" >"$work/stale"

status=0
if [[ -s "$work/new" ]]; then
    echo "deadcode-gate: new dead code. No main package reaches these functions:"
    sed 's/^/  /' "$work/new"
    echo "Delete each one, or make it reachable. Run deadcode -whylive=<function> to check a doubt."
    status=1
fi
if [[ -s "$work/stale" ]]; then
    echo "deadcode-gate: $baseline lists functions that are no longer dead or no longer exist:"
    sed 's/^/  /' "$work/stale"
    echo "Run bin/deadcode-gate.sh --update, then commit $baseline."
    status=1
fi
if ((status == 0)); then
    echo "deadcode-gate: OK ($(wc -l <"$work/current" | tr -d ' ') baselined, 0 new)"
fi
exit "$status"
