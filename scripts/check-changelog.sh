#!/usr/bin/env bash
# Changelog and feature-list check: a pull request that changes what a consuming project gets
# also updates CHANGELOG.md, and a new skill also reaches the README skills table.
#
#   scripts/check-changelog.sh <base-ref> <head-ref>
#
# Three rules:
#   1. A consumer-facing change adds a CHANGELOG.md entry. A consumer-facing path is a file under
#      skills/, commands/, hooks/, templates/, bin/, tools/, languages/, frameworks/, actions/ or
#      git-hooks/, or the root CLAUDE.md. A test file, a dependency lock, and a docs-only change
#      are exempt. The label `no-changelog` and a `renovate/` branch skip this rule.
#   2. CHANGELOG.md keeps its shape. Each heading reads `## YYYY-MM-DD - Title`. Each entry opens
#      with `**Action`, as in `**Action.**`, `**Action: optional.**` or `**No action.**`. A new
#      entry sits at the top, never older than the entry that was on top before.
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
elif printf '%s\n' "${PR_LABELS:-}" | grep -qxF "$SKIP_LABEL"; then
  echo "changelog: label '$SKIP_LABEL' set - rule 1 skipped. Reviewer: confirm no project must act."
elif [[ "${PR_BRANCH:-}" == renovate/* ]]; then
  echo "changelog: renovate branch - rule 1 skipped"
else
  added=$(git diff -U0 "$base...$head" -- CHANGELOG.md | grep -cE '^\+## ' || true)
  if [ "$added" -eq 0 ]; then
    note "This pull request changes consumer-facing files but adds no CHANGELOG.md entry.

Consumer-facing files changed:
$(printf '%s\n' "$consumer" | sed 's/^/  /')

Add an entry under the intro of CHANGELOG.md:
  ## $(date +%Y-%m-%d) - <what changed>
  **Action.** <what a project does after the bump>   (or **No action.** <what changed>)
No project needs to act and nothing is worth a line? Add the label '$SKIP_LABEL' and say why in the body."
  else
    echo "changelog: $added new entry in CHANGELOG.md"
  fi
fi

# Rule 2: CHANGELOG.md keeps its shape. Read the file as the head commit has it.
if git cat-file -e "$head:CHANGELOG.md" 2>/dev/null; then
  shape=$(git show "$head:CHANGELOG.md" | awk '
    function bad(msg) { print "line " NR ": " msg; }
    /^## / {
      if (want) bad("the entry above has no **Action** or **No action** line");
      want = 1
      if ($0 !~ /^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] - ./) {
        bad("heading is not `## YYYY-MM-DD - Title`: " $0); want = 0; next
      }
      next
    }
    want && NF {
      if ($0 !~ /^\*\*(Action|No action)[.:]/) bad("an entry opens with **Action** or **No action**, not: " $0)
      want = 0
    }
    END { if (want) bad("the last entry has no **Action** or **No action** line") }
  ')
  if [ -n "$shape" ]; then
    note "CHANGELOG.md has a shape fault:
$(printf '%s\n' "$shape" | sed 's/^/  /')"
  fi
  # A new entry goes on top. Compare the top date with the top date of the base.
  top() { grep -m1 -oE '^## [0-9]{4}-[0-9]{2}-[0-9]{2}' | cut -c4-; }
  new_top=$(git show "$head:CHANGELOG.md" | top || true)
  old_top=$(git show "$base:CHANGELOG.md" 2>/dev/null | top || true)
  if [ -n "$new_top" ] && [ -n "$old_top" ] && [[ "$new_top" < "$old_top" ]]; then
    note "The top entry of CHANGELOG.md is dated $new_top. The top entry on the base is dated $old_top. Put a new entry above the older ones, newest first."
  fi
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
