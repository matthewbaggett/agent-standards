#!/usr/bin/env bash
# Changelog and feature-list check: a pull request that changes what a consuming project gets
# also adds a file under .changelog/, and a new skill also reaches the README skills table.
#
#   scripts/check-changelog.sh <base-ref> <head-ref>
#
# Three rules:
#   1. A consumer-facing change adds a file under .changelog/. A consumer-facing path is a file under
#      skills/, commands/, hooks/, templates/, bin/, tools/, languages/, frameworks/, actions/ or
#      git-hooks/, or the root CLAUDE.md. A test file, a dependency lock, and a docs-only change
#      are exempt. The label `no-changelog` and a `renovate/` branch skip this rule.
#   2. Each file is named `.changelog/YYYY-MM-DD-short-name.md`. Line 1 is `# Title`. The text
#      opens with `**Action`, as in `**Action.**`, `**Action: optional.**` or `**No action.**`.
#      CHANGELOG.md holds the older entries and takes no new one.
#   3. A new `skills/<name>/SKILL.md` has `<name>` in backticks in README.md.
#
# Input (environment, so a workflow passes the event payload and the script stays testable):
#   PR_LABELS  the label names, one per line.
#   PR_BRANCH  the head branch name. Optional.
#
# Exit 0 = pass. 1 = a rule failed. 64 = usage error.
set -euo pipefail

base=${1:-}
head=${2:-}
if [ -z "$base" ] || [ -z "$head" ]; then
  echo "usage: check-changelog.sh <base-ref> <head-ref>" >&2
  exit 64
fi

SKIP_LABEL='no-changelog'
CONSUMER_RE='^(skills|commands|hooks|templates|bin|tools|languages|frameworks|actions|git-hooks)/|^CLAUDE\.md$'
EXEMPT_RE='\.test\.(sh|js|py|php)$|_test\.go$|/testdata/|(^|/)go\.(mod|sum)$|\.sample\.'

fail=0
problems=()
note() { problems+=("$1"); fail=1; }

# Three-dot: only what this branch adds since it left the base.
changed=$(git diff --name-only "$base...$head")

# Rule 1: a consumer-facing change adds an entry.
consumer=$(printf '%s\n' "$changed" | grep -E "$CONSUMER_RE" | grep -Ev "$EXEMPT_RE" || true)
if [ -z "$consumer" ]; then
  echo "changelog: no consumer-facing change - rule 1 exempt"
elif grep -qxF "$SKIP_LABEL" <<<"${PR_LABELS:-}"; then
  echo "changelog: label '$SKIP_LABEL' set - rule 1 skipped. Reviewer: confirm no project must act."
elif [[ "${PR_BRANCH:-}" == renovate/* ]]; then
  echo "changelog: renovate branch - rule 1 skipped"
else
  added=$(git diff --no-renames --name-only --diff-filter=A "$base...$head" -- '.changelog/*.md' |
    grep -cv '^\.changelog/README\.md$' || true)
  if [ "$added" -eq 0 ]; then
    note "This pull request changes consumer-facing files but adds no file under .changelog/.

Consumer-facing files changed:
$(printf '%s\n' "$consumer" | sed 's/^/  /')

Add a file, .changelog/$(date +%Y-%m-%d)-short-name.md:
  # <what changed>

  **Action.** <what a project does after the bump>   (or **No action.** <what changed>)
No project needs to act and nothing is worth a line? Add the label '$SKIP_LABEL' and say why in the body."
  else
    echo "changelog: $added new file under .changelog/"
  fi
fi

# Rule 2: each entry file keeps its shape. Read the files as the head commit has them.
files=$(git ls-tree -r --name-only "$head" -- .changelog | grep -v '^\.changelog/README\.md$' || true)
while IFS= read -r path; do
  [ -n "$path" ] || continue
  if ! [[ "$path" =~ ^\.changelog/[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9-]+\.md$ ]]; then
    note "$path has a wrong name. Use .changelog/YYYY-MM-DD-short-name.md, in lower case."
    continue
  fi
  shape=$(git show "$head:$path" | awk '
    NR == 1 { if ($0 !~ /^# ./) print "line 1 is not `# Title`"; next }
    NF { seen = 1; if ($0 !~ /^\*\*(Action|No action)[.:]/) print "the text opens with **Action** or **No action**, not: " $0; exit }
    END { if (!seen) print "there is no **Action** or **No action** line" }
  ')
  if [ -n "$shape" ]; then
    note "$path has a shape fault:
$(printf '%s\n' "$shape" | sed 's/^/  /')"
  fi
done <<<"$files"

# CHANGELOG.md is the old history. It gets no new entry. Count the headings, so a typo fix passes.
headings() { git show "$1:CHANGELOG.md" 2>/dev/null | grep -c '^## ' || true; }
if [ "$(headings "$head")" -gt "$(headings "$(git merge-base "$base" "$head")")" ]; then
  note "CHANGELOG.md takes no new entry. Move it to a file of its own: .changelog/$(date +%Y-%m-%d)-short-name.md"
fi

# Rule 3: a new skill reaches the README skills table.
new_skills=$(git diff --name-only --diff-filter=A "$base...$head" -- 'skills/*/SKILL.md' || true)
if [ -n "$new_skills" ]; then
  readme=$(git show "$head:README.md" 2>/dev/null || true)
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    name=${path#skills/}
    name=${name%/SKILL.md}
    # A here-string, not a pipe: grep -q exits early, and printf then dies on SIGPIPE.
    # Under pipefail that reads as a miss once the README outgrows the pipe buffer.
    if ! grep -qF "\`$name\`" <<<"$readme"; then
      note "The new skill '$name' is not in README.md. Add a row for \`$name\` to the skills table."
    fi
  done <<<"$new_skills"
fi

if [ "$fail" = 0 ]; then
  echo "changelog: pass"
  exit 0
fi

{
  echo "changelog: this pull request fails the changelog check."
  for p in "${problems[@]}"; do
    echo
    echo "$p"
  done
} >&2
exit 1
