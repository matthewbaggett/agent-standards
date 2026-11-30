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
# It runs alex too, through tools/alex/run-alex.sh, the way bin/lint-prose-quality.php does. So a
# tracker body gets the same inclusive-language check as a tracked file. alex comes from
# ALEX_ROOT, from tools/alex/node_modules, or from the php8.5-tools image through docker.
# With no alex available, the script notes it on STDERR and goes on, as the PHP script does.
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

# Vale comes from `vcs vale` (vcs v0.0.12 and later), else from a `vale` binary on PATH. The
# ci-runner image ships vcs and no separate vale. An older vcs has no such verb, so the probe
# fails and the script uses the binary.
vale=(vale)
if command -v vcs >/dev/null 2>&1 && vcs vale --version >/dev/null 2>&1; then
    vale=(vcs vale)
elif ! command -v vale >/dev/null 2>&1; then
    echo "lint-prose: neither vcs vale nor vale is installed (mise install) — cannot check" >&2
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
json="$("${vale[@]}" --config .vale.ini --output=JSON "$tmp" || true)"

vale_findings="$(echo "$json" | jq --arg f "$tmp" '.[$f] // []')"

# alex's report goes to STDERR, so the command keeps STDERR and drops STDOUT. Exit 3 means no
# alex is available. tools/alex/filter.json lists the findings to drop, the same list the PHP
# script reads.
alex_findings='[]'
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
alex_status=0
# A caller that lints many drafts sets ALEX_PROBE_CACHE, the run scope of run-alex.sh. Many
# drafts repeat the same text. The scope then keeps each alex answer under a hash of the text,
# and a repeat reads it back. The answer holds the exit status on line one and the report after
# it. The report names lines and matches, not the file, so a repeat gets the same findings.
# run-alex.sh --stop removes these files with the rest of the scope. A run of alex that did not
# happen (status 3) is not kept.
alex_key=""
if [ -n "${ALEX_PROBE_CACHE:-}" ]; then
    alex_key="$ALEX_PROBE_CACHE--report.$( (shasum -a 256 "$tmp" 2>/dev/null || cksum "$tmp") | cut -d' ' -f1)"
fi
if [ -n "$alex_key" ] && [ -s "$alex_key" ]; then
    alex_status="$(head -n1 "$alex_key")"
    alex_report="$(tail -n +2 "$alex_key")"
else
    alex_report="$("$here/../alex/run-alex.sh" "$tmp" 2>&1 >/dev/null)" || alex_status=$?
    if [ -n "$alex_key" ] && [ "$alex_status" -lt 2 ]; then
        printf '%s\n%s\n' "$alex_status" "$alex_report" >"$alex_key.$$" && mv "$alex_key.$$" "$alex_key"
    fi
fi
if [ "$alex_status" = "3" ]; then
    echo "lint-prose: $alex_report. Skipping the inclusive-language check" >&2
elif ! alex_findings="$(echo "$alex_report" | jq --slurpfile f "$here/../alex/filter.json" '
    [(.[0].messages // [])[]
     | select((.source as $s | $f[0].droppedSources | index($s) | not)
              and (.ruleId as $r | $f[0].droppedRuleIds | index($r) | not))
     | {Line: .line, Message: .reason, Match: .actual, Check: ("alex." + (.ruleId // "unknown"))}]' 2>/dev/null)"; then
    echo "lint-prose: alex did not return valid JSON. Skipping the inclusive-language check" >&2
    alex_findings='[]'
fi

findings="$(jq -s 'add' <<<"$vale_findings $alex_findings")"
total="$(echo "$findings" | jq 'length')"

if [ "$total" = "0" ]; then
    echo "lint-prose: clean — no findings."
    exit 0
fi

echo "$findings" | jq -r '.[] | "line \(.Line): \(.Message)\n  > \(.Match)\n"'

# One fix hint for each kind of finding that fired, so the writer knows the next edit and not
# only the rule. The Check field is `Style.Rule` for Vale and `alex.<rule>` for alex. A kind
# with no entry gets the last hint. The list is sorted and has no repeats.
hints="$(echo "$findings" | jq -r '
    def hint:
        (.Check // "") as $c
        | if   ($c | startswith("Readability.")) then "Readability: split long sentences. Use short words. Put one fact in each sentence."
          elif $c == "Microsoft.We" or $c == "Microsoft.FirstPerson" then "Person: name the actor. Write \"this change\" or \"the script\", not \"we\" or \"I\"."
          elif $c == "Microsoft.Passive" then "Passive voice: say who does the action. Write \"the host mounts the disk\", not \"the disk is mounted\"."
          elif $c == "Microsoft.Acronyms" then "Acronym: define it once in the same text, as in \"Preboot Execution Environment (PXE)\". Or put the name in a code span."
          elif $c == "ASD-STE100.NoSemicolons" or $c == "Microsoft.Semicolon" then "Semicolon: end the sentence there and start a new one."
          elif $c == "ASD-STE100.However" then "However: write \"but\"."
          elif $c == "Microsoft.Dashes" then "Dash: remove the spaced dash. Use a comma, a colon, or a new sentence."
          elif ($c | startswith("alex.")) then "Inclusive language: use the neutral word that the finding names."
          elif $c == "ASD-STE100.WordsToAvoid" or ($c | test("^Microsoft\\.(Vocab|Avoid|Wordiness|Jargon|Adverbs|Negative)$")) then "Word choice: swap each flagged word for the word that the finding names."
          else "Rewrite the text that the finding quotes, as its message says." end;
    [.[] | hint] | unique | .[] | "  - " + .')"
if [ -n "$hints" ]; then
    echo "To fix:" >&2
    echo "$hints" >&2
    echo "The common swaps are in docs/Topics/Prose-Primer.md. From a consuming project, that" >&2
    echo "path is .claude/agent-standards/docs/Topics/Prose-Primer.md." >&2
fi

echo "lint-prose: $total finding(s) above — every one blocks. Fix each one before posting, or" >&2
echo "have a specific, statable reason it's a deliberate house-style choice." >&2
# Named from the agent-standards repo root, because that is where this script lives. A
# consuming project reads the same file one level down, at
# .claude/agent-standards/docs/Topics/ASD-STE100.md.
echo "See docs/Topics/ASD-STE100.md in agent-standards — from a consuming project, that" >&2
echo "path is .claude/agent-standards/docs/Topics/ASD-STE100.md." >&2
exit 1
