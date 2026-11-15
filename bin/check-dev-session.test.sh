#!/usr/bin/env bash
# Test for bin/check-dev-session.py. Run it from anywhere:  bin/check-dev-session.test.sh
# It runs the unit tests of bin/check-dev-session.test.py, then the checker itself on the
# shipped template, so a change to the skill, the briefs or the template that breaks the pair
# fails here. Needs python3 only.
set -uo pipefail

command -v python3 >/dev/null 2>&1 || { echo "check-dev-session.test: python3 is not installed" >&2; exit 2; }

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
ROOT=$(cd "$HERE/.." && pwd -P)
fail=0
expect() { # name, status
    if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi
}

python3 -I "$HERE/check-dev-session.test.py" >/dev/null 2>&1
expect "the unit tests pass" $?

python3 -I "$HERE/check-dev-session.py" --room "$ROOT/templates/dev-session.yaml" \
    --briefs "$ROOT/skills/dev-session/briefs.md" >/dev/null 2>&1
expect "the checker accepts the shipped template" $?

if out=$(python3 -I "$HERE/check-dev-session.py" --room "$ROOT/templates/dev-session.yaml" \
    --briefs "$ROOT/skills/dev-session/briefs.md" --dry-run 2>&1) && ! printf '%s' "$out" | grep -q '{{'; then
    ok=0
else
    ok=1
fi
expect "the dry run fills every placeholder" "$ok"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
sed 's/^gate: |/gate_removed: |/' "$ROOT/templates/dev-session.yaml" >"$TMP/room.yaml"
python3 -I "$HERE/check-dev-session.py" --room "$TMP/room.yaml" \
    --briefs "$ROOT/skills/dev-session/briefs.md" >/dev/null 2>&1
[ $? -eq 1 ]
expect "the checker rejects a room file with no gate" $?

exit "$fail"
