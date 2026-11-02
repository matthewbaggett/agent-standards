#!/usr/bin/env bash
# Test for bin/project-state.sh. Run it from anywhere:  bin/project-state.test.sh
# bin/worktree-scripts.test.sh runs it too, so CI covers it. Needs git.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

command -v git >/dev/null 2>&1 || { echo "project-state.test: git is not installed" >&2; exit 2; }
unset CLAUDE_PROJECT_DIR AGENT_STANDARDS_STATE_FILE AGENT_STANDARDS_STATE_NAME

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
PS=$REPO/bin/project-state.sh

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

git init -q -b main "$TMP/proj"
git -C "$TMP/proj" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m one
cd "$TMP/proj" || exit 2
F=$TMP/proj/.agent-standards-state.yml

# --- path, init, exclude ----------------------------------------------------------
[ "$("$PS" path)" = "$F" ]; expect "path: names the file in the workroot" $?
"$PS" validate 2>/dev/null; [ $? -eq 3 ]; expect "validate: exit 3 when the file is missing" $?
"$PS" get schema_version; [ $? -eq 1 ]; expect "get: exit 1 when the file is missing" $?
out=$("$PS" init 2>/dev/null); rc=$?
expect "init: exits 0" "$rc"
[ "$out" = "$F" ] && [ -f "$F" ]; expect "init: prints the path and creates the file" $?
[ "$("$PS" get schema_version)" = 1 ]; expect "init: writes schema_version" $?
"$PS" get created | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$'; expect "init: writes a created time" $?
grep -qxF '/.agent-standards-state.yml' "$TMP/proj/.git/info/exclude"; expect "init: adds the file to .git/info/exclude" $?
[ -z "$(git status --porcelain)" ]; expect "init: git sees no change" $?
before=$(cat "$F")
"$PS" init >/dev/null 2>&1
[ "$(cat "$F")" = "$before" ]; expect "init: a second run changes nothing" $?
[ "$(grep -cxF '/.agent-standards-state.yml' "$TMP/proj/.git/info/exclude")" = 1 ]; expect "init: lists the exclude line once" $?
"$PS" validate; expect "validate: passes on a fresh file" $?

# --- set, get, unset, list ----------------------------------------------------------
"$PS" set working_agreement.mode pr; expect "set: takes a known key" $?
[ "$("$PS" get working_agreement.mode)" = pr ]; expect "get: reads it back" $?
"$PS" set working_agreement.mode ask-permission
[ "$("$PS" get working_agreement.mode)" = ask-permission ] && [ "$(grep -c '^working_agreement.mode:' "$F")" = 1 ]; expect "set: replaces a key in place" $?
"$PS" set working_agreement.mode nonsense 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses a value outside the enum" $?
[ "$("$PS" get working_agreement.mode)" = ask-permission ]; expect "set: a refused value leaves the old one" $?
"$PS" set made.up.key x 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses an unknown key" $?
"$PS" set x.note 'say "hi" \ there' ; expect "set: takes any value under x." $?
[ "$("$PS" get x.note)" = 'say "hi" \ there' ]; expect "get: round-trips quotes and backslashes" $?
"$PS" set Bad_Key x 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses a bad key name" $?
"$PS" set schema_version 9 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses schema_version" $?
"$PS" set self_check.last_run yesterday 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses a bad time" $?
"$PS" set self_check.last_run 2026-10-24T09:00:00Z; expect "set: takes a UTC time" $?
"$PS" set x.multi $'a\nb' 2>/dev/null; [ $? -eq 2 ]; expect "set: refuses a multi-line value" $?
"$PS" get never.set; [ $? -eq 1 ]; expect "get: exit 1 for an unset key" $?
"$PS" get "x.not" ; [ $? -eq 1 ]; expect "get: a key prefix is not a match" $?
"$PS" get updated | grep -q 'Z$'; expect "set: stamps updated" $?
"$PS" list | grep -q "^working_agreement.mode	ask-permission$"; expect "list: prints key TAB value" $?
"$PS" unset x.note; expect "unset: removes a key" $?
"$PS" get x.note; [ $? -eq 1 ]; expect "unset: the key is gone" $?
"$PS" validate; expect "validate: passes after writes" $?
[ -z "$(find "$TMP/proj" -maxdepth 1 -name '.agent-standards-state.yml.*')" ]; expect "write: leaves no temp file or lock" $?

# --- a worktree reads and writes the same file -----------------------------------------
git worktree add -q -b feature/x "$TMP/proj/.claude/worktrees/x" 2>/dev/null
ln -s "$F" "$TMP/proj/.claude/worktrees/x/.agent-standards-state.yml"
[ -z "$(git -C "$TMP/proj/.claude/worktrees/x" status --porcelain)" ]; expect "worktree: the link is excluded from git" $?
(cd "$TMP/proj/.claude/worktrees/x" && "$PS" set checklist.daily.last_run 2026-10-24T10:00:00Z)
[ "$("$PS" get checklist.daily.last_run)" = 2026-10-24T10:00:00Z ]; expect "worktree: a write lands in the workroot file" $?
[ -f "$F" ] && [ ! -L "$F" ]; expect "worktree: the workroot file stays a regular file" $?

# --- the lock ----------------------------------------------------------------------------
mkdir "$F.lock"
STATE_LOCK_TRIES=3 "$PS" set x.a 1 2>/dev/null; [ $? -eq 5 ]; expect "lock: exit 5 when a live lock holds" $?
printf '%s\n' "$$" >"$F.lock/pid"
STATE_LOCK_TRIES=3 "$PS" set x.a 1 2>/dev/null; [ $? -eq 5 ]; expect "lock: a lock held by a live process holds" $?
printf '%s\n' 999999 >"$F.lock/pid"
"$PS" set x.a 1; expect "lock: a lock held by a dead process is taken over" $?
[ ! -e "$F.lock" ]; expect "lock: released after a write" $?

# Twenty parallel writers lose no write.
for i in $(seq 1 20); do STATE_LOCK_TRIES=1000 "$PS" set "x.k$i" "$i" & done
wait
n=$("$PS" list | grep -c '^x.k'); [ "$n" = 20 ]; expect "lock: twenty parallel writers lose no write" $?
"$PS" validate; expect "lock: the file is still valid after parallel writes" $?

# --- validate: malformed and stale -----------------------------------------------------------
cp "$F" "$TMP/good.yml"
printf 'this is not a key\n' >>"$F"
"$PS" validate 2>/dev/null; [ $? -eq 1 ]; expect "validate: exit 1 on a malformed line" $?
cp "$TMP/good.yml" "$F"
grep -v '^schema_version' "$TMP/good.yml" >"$F"
"$PS" validate 2>/dev/null; [ $? -eq 1 ]; expect "validate: exit 1 when schema_version is missing" $?
sed 's/^schema_version: 1/schema_version: 0/' "$TMP/good.yml" >"$F"
"$PS" validate 2>/dev/null; [ $? -eq 4 ]; expect "validate: exit 4 on a stale schema" $?
printf 'x.bad: "unclosed\n' >>"$TMP/good.yml"
cp "$TMP/good.yml" "$F"
"$PS" validate 2>/dev/null; [ $? -eq 1 ]; expect "validate: exit 1 on an unclosed quote" $?

# --- the name override and the schema listing ---------------------------------------------------
out=$(AGENT_STANDARDS_STATE_NAME=.other.yml "$PS" init 2>/dev/null)
[ "$out" = "$TMP/proj/.other.yml" ] && grep -qxF '/.other.yml' "$TMP/proj/.git/info/exclude"; expect "name: \$AGENT_STANDARDS_STATE_NAME renames the file and its exclude line" $?
"$PS" schema | awk -F'\t' 'NF != 4 { exit 1 }'; expect "schema: every row has four columns" $?
"$PS" bogus 2>/dev/null; [ $? -eq 2 ]; expect "usage: an unknown command exits 2" $?

# --- checklist keys, claim, and checklist-finish -----------------------------------------------
for c in hourly daily weekly monthly; do
    "$PS" set "checklist.$c.last_run" 2026-10-24T09:00:00Z 2>/dev/null; expect "checklist: $c.last_run is a known key" $?
done
"$PS" set checklist.hourly.last_result maybe 2>/dev/null; [ $? -eq 2 ]; expect "checklist: last_result refuses a value outside the enum" $?
"$PS" claim checklist.daily.lock_until 60; expect "claim: takes a free lock" $?
"$PS" get checklist.daily.lock_until | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$'; expect "claim: writes a UTC time" $?
"$PS" claim checklist.daily.lock_until 60; [ $? -eq 1 ]; expect "claim: a held lock exits 1" $?
"$PS" set checklist.daily.lock_until 2020-01-01T00:00:00Z
"$PS" claim checklist.daily.lock_until 60; expect "claim: takes over an expired lock" $?
"$PS" claim x.note 60 2>/dev/null; [ $? -eq 2 ]; expect "claim: refuses a key that is not a time key" $?
"$PS" claim checklist.daily.lock_until soon 2>/dev/null; [ $? -eq 2 ]; expect "claim: refuses a bad number of seconds" $?
before=$("$PS" get checklist.daily.last_run)
"$PS" checklist-finish daily failed; expect "finish: failed exits 0" $?
[ "$("$PS" get checklist.daily.last_run)" = "$before" ]; expect "finish: a failed run keeps the old last_run" $?
[ "$("$PS" get checklist.daily.last_result)" = failed ]; expect "finish: a failed run writes the result" $?
"$PS" get checklist.daily.last_finished >/dev/null; expect "finish: a failed run writes last_finished" $?
"$PS" get checklist.daily.lock_until >/dev/null 2>&1; [ $? -eq 1 ]; expect "finish: removes the lock" $?
"$PS" set checklist.daily.last_run 2020-01-01T00:00:00Z
"$PS" checklist-finish daily findings
[ "$("$PS" get checklist.daily.last_run)" = "$("$PS" get checklist.daily.last_finished)" ] \
    && [ "$("$PS" get checklist.daily.last_run)" != 2020-01-01T00:00:00Z ]; expect "finish: findings resets the clock" $?
"$PS" checklist-finish yearly ok 2>/dev/null; [ $? -eq 2 ]; expect "finish: refuses an unknown cadence" $?
"$PS" checklist-finish daily maybe 2>/dev/null; [ $? -eq 2 ]; expect "finish: refuses an unknown result" $?
"$PS" unset x.bad
"$PS" validate; expect "validate: passes after the checklist writes" $?
# Two claims at once: exactly one wins.
"$PS" unset checklist.monthly.lock_until
for i in 1 2 3 4 5 6; do
    { "$PS" claim checklist.monthly.lock_until 60 >/dev/null 2>&1 && echo won >>"$TMP/wins"; } &
done
wait
[ "$(wc -l <"$TMP/wins" | tr -d ' ')" = 1 ]; expect "claim: six tries leave one winner" $?

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
