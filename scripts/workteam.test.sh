#!/usr/bin/env bash
# Test for the workteam skill, its command pointer, its topic doc, and their registration.
# Run it from anywhere:  scripts/workteam.test.sh
# It reads files only. It needs no network and no session tools.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

SKILL=skills/workteam/SKILL.md
CMD=commands/workteam.md
DOC=docs/Topics/Meta-Project-Workteam.md
pass=0 fail=0
t() { # name, then the command that must succeed
    local name=$1
    shift
    if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $name"; fi
}
link_is() { [ "$(readlink "$1")" = "$2" ]; }

for f in "$SKILL" "$CMD" "$DOC"; do t "$f exists" test -f "$f"; done

t "skill frontmatter names the skill" grep -q '^name: workteam$' "$SKILL"
t "skill frontmatter has a description" grep -q '^description: .' "$SKILL"
t "command points at the skill" grep -q 'Invoke the .workteam. skill' "$CMD"

for h in 'Gate: ' 'The merge gate' 'Admission: ' 'One tick' 'Worked example tick' 'The report'; do
    t "skill has the section '$h'" grep -q "^## $h" "$SKILL"
done
t "doc has the failure log" grep -q '^## Failure log' "$DOC"
t "doc has the open gaps" grep -q '^## Open gaps' "$DOC"

# Every row id the skill cites exists in the doc's failure log.
while read -r id; do
    t "failure log has row $id" grep -q "^| $id |" "$DOC"
done < <(grep -o 'row N[0-9]*' "$SKILL" | sed 's/row //' | sort -u)

# Every relative link in the three files resolves, anchors aside.
for f in "$SKILL" "$CMD" "$DOC"; do
    while read -r link; do
        t "$f link $link resolves" test -e "$(dirname "$f")/$link"
    done < <(grep -o '](\.[^)#]*' "$f" | sed 's/^](//')
done

t "README registers the skill" grep -q '^| .workteam. |' README.md
t "README registers the doc" grep -q 'Meta-Project-Workteam.md' README.md
t "README registers the command" grep -q 'commands/workteam.md' README.md

t "this repo links the skill" link_is .claude/skills/workteam ../../skills/workteam
t "this repo links the command" link_is .claude/commands/workteam.md ../../commands/workteam.md

echo "workteam.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
