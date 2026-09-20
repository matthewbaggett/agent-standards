#!/usr/bin/env bash
# Canonical copy: agent-standards/tools/vale/lint-prose.sh. Symlink this file into a consuming
# project as `bin/lint-prose.sh` — see agent-standards/README.md's "Requirements on the consuming
# project". It reads the same .vale.ini and the same tools/vale/styles/ rules that
# bin/lint-prose-quality.php reads, so a project keeps no copy of the script and no copy of the rules.
#
# Lints arbitrary prose against ASD-STE100 via Vale — for text that never becomes a tracked
# file, like a draft PR body or a Forgejo comment. bin/lint-prose-quality.php only ever reads tracked
# paths (docs/**/*.md, CLAUDE.md, README.md), diff- or whole-tree-scoped, so it has no way to
# check a string that exists only in a draft. This script hands Vale the same style config
# (.vale.ini) against a throwaway temp file instead — same rules, same source of truth, just a
# different, un-tracked input.
#
# Usage:
#   ./bin/lint-prose.sh < draft-pr-body.md          # stdin
#   ./bin/lint-prose.sh path/to/draft.md            # a file on disk
#   ./bin/lint-prose.sh "Fixes the thing, see #42"  # inline text
#
# Every line counts — there is no diff to scope against, since this prose has no git history.
# Zero-tolerance: every Vale finding fails the exit code, ASD-STE100, Microsoft, and
# Readability alike — same as bin/lint-prose-quality.php. Fix it, or have a specific, statable
# reason it's a deliberate house-style choice (CLAUDE.md's ASD-STE100 section has the standing
# example: this org's own spaced em dashes), before this text gets posted.
#
# Exit 0 = clean. Exit 1 = at least one finding. Exit 2 = could not run the check (vale/jq
# missing, no input).
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$root"

if ! command -v vale >/dev/null 2>&1; then
    echo "lint-prose: vale is not installed (mise install) — cannot check" >&2
    exit 2
fi
if ! command -v jq >/dev/null 2>&1; then
    echo "lint-prose: jq is not installed — cannot parse vale's output" >&2
    exit 2
fi

# A plain `mktemp` gives a securely-created, extensionless temp file on both BSD (macOS) and
# GNU mktemp. Renaming it to add `.md` is what makes Vale treat it as Markdown. Templating the
# suffix directly (`mktemp ....XXXXXX.md`) is NOT portable — BSD mktemp only substitutes a
# trailing run of X's, so anything after them (`.md`) is left as literal, unsubstituted text.
tmp="$(mktemp)"
mv "$tmp" "$tmp.md"
tmp="$tmp.md"
trap 'rm -f "$tmp"' EXIT

if [ $# -eq 0 ]; then
    cat > "$tmp"
elif [ -f "$1" ]; then
    cat "$1" > "$tmp"
else
    printf '%s\n' "$1" > "$tmp"
fi

if [ ! -s "$tmp" ]; then
    echo "lint-prose: no input" >&2
    exit 2
fi

# Vale's own exit code is non-zero whenever it finds anything — its normal "I ran and found
# issues" result, not a failure to run — so `|| true` keeps `set -e` from treating a finding as
# a script error (bin/lint-prose-quality.php notes the same quirk).
json="$(vale --config .vale.ini --output=JSON "$tmp" || true)"

findings="$(echo "$json" | jq -r --arg f "$tmp" '.[$f] // []')"
total="$(echo "$findings" | jq 'length')"

if [ "$total" = "0" ]; then
    echo "lint-prose: clean — no findings."
    exit 0
fi

echo "$findings" | jq -r '.[] | "line \(.Line): \(.Message)\n  > \(.Match)\n"'

echo "lint-prose: $total finding(s) above — every one blocks. Fix each one before posting, or" >&2
echo "have a specific, statable reason it's a deliberate house-style choice." >&2
# Named from the agent-standards repo root, because that is where this script lives. A
# consuming project reads the same file one level down, at
# .claude/agent-standards/docs/Topics/ASD-STE100.md.
echo "See docs/Topics/ASD-STE100.md in agent-standards — from a consuming project, that" >&2
echo "path is .claude/agent-standards/docs/Topics/ASD-STE100.md." >&2
exit 1
