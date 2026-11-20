#!/usr/bin/env bash
# Test for the opt-in auto-update in hooks/check-wiring.sh. Run it from anywhere:
#   hooks/check-wiring.test.sh
#
# Each case builds a scratch project. Its .claude/agent-standards is a clone of a scratch
# upstream, which is a copy of this working tree. The upstream then gets a new commit. Needs jq,
# git, and tar. It starts no container, and it never touches the real repo.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail
# A pipeline sets these. The cases below set them on purpose, so a run in CI reads the same.
unset GITHUB_ACTIONS GITHUB_BASE_REF CI

for tool in jq git tar; do
    command -v "$tool" >/dev/null 2>&1 || { echo "check-wiring.test: $tool is not installed" >&2; exit 2; }
done

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# The session check lists a missing fj or tea. A CI machine has neither. Stubs that print one
# login keep the "silent" cases about the wiring and not about this machine.
STUBS="$TMP/stubs"
mkdir -p "$STUBS"
for t in fj tea; do
    printf '#!/bin/sh\necho "stub https://git.example.invalid robot"\n' >"$STUBS/$t"
    chmod +x "$STUBS/$t"
done
export PATH="$STUBS:$PATH"

GIT=(git -c user.name=test -c user.email=test@example.invalid)
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() {  # description, condition exit status
    if [ "$2" -eq 0 ]; then ok; else bad "$1"; show_out; fi
}
# A failed case prints the last captured hook output. A flaky failure on a CI runner then
# leaves evidence in the log. Issue 469 had none.
show_out() {
    [ -n "${out+set}" ] || return 0
    echo "--- hook output, ${#out} bytes ---" >&2
    printf '%s\n' "$out" >&2
    echo "--- end of hook output ---" >&2
}
# has <text>: the last captured output holds <text>. It reads the output from a here-string.
# `printf | grep -q` under pipefail fails when grep exits before printf finishes its write.
has() { grep -q -- "$1" <<<"$out"; }

UP="$TMP/upstream"
mkdir -p "$UP"
git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$UP" -xf -
"${GIT[@]}" -C "$UP" init -q -b main
"${GIT[@]}" -C "$UP" add -A
"${GIT[@]}" -C "$UP" commit -q -m "Copy the standards"

upstream_commit() {  # a new upstream commit that adds a file
    mkdir -p "$UP/skills/brand-new-$1"
    printf -- '---\nname: brand-new-%s\n---\n' "$1" >"$UP/skills/brand-new-$1/SKILL.md"
    "${GIT[@]}" -C "$UP" add -A
    "${GIT[@]}" -C "$UP" commit -q -m "Add skill $1"
}

# A committed, installed project. $2 is the content of the flag file, or empty for no file.
new_project() {
    local p="$TMP/$1"
    mkdir -p "$p/.claude"
    git clone -q "$UP" "$p/.claude/agent-standards"
    printf '[submodule ".claude/agent-standards"]\n\tpath = .claude/agent-standards\n' >"$p/.gitmodules"
    bash "$p/.claude/agent-standards/bin/install.sh" "$p" >/dev/null
    : >"$p/hk.pkl"   # a project with no hk.pkl gets a session note. The cases below test silence.
    [ -n "${2:-}" ] && printf '%s\n' "$2" >"$p/.claude/agent-standards.conf"
    "${GIT[@]}" -C "$p" init -q -b main
    "${GIT[@]}" -C "$p" add -A 2>/dev/null
    "${GIT[@]}" -C "$p" commit -q -m "Install"
    printf '%s' "$p"
}
wiring() { CLAUDE_PROJECT_DIR="$1" bash "$1/.claude/agent-standards/hooks/check-wiring.sh" "${@:2}" 2>&1; }
sub_head() { git -C "$1/.claude/agent-standards" rev-parse HEAD; }

# --- Flag off (no file): the hook warns and changes nothing ------------------
P=$(new_project off "")
upstream_commit one
before=$(sub_head "$P")
out=$(wiring "$P"); rc=$?
expect "off: exits 0" "$rc"
[ -z "$out" ]; expect "off: nothing printed while the pin stays put" $?
[ "$(sub_head "$P")" = "$before" ]; expect "off: the pin did not move" $?

# A stale install with the flag off still gets the plain warning.
P=$(new_project off-drift "")
printf '\n# old\n' >>"$P/.claude/check-wiring.sh"
out=$(wiring "$P")
has 'WARNING: this project'; expect "off: drift still warns" $?
! has 'auto-update'; expect "off: no auto-update line" $?
grep -q '# old' "$P/.claude/check-wiring.sh"; expect "off: the stale copy is untouched" $?

# --- Flag explicitly off ------------------------------------------------------
P=$(new_project explicit-off "auto-update=false")
before=$(sub_head "$P")
wiring "$P" >/dev/null
[ "$(sub_head "$P")" = "$before" ]; expect "false: the pin did not move" $?

# --- Flag on: the pin moves, the installer runs, nothing is committed --------
P=$(new_project on "auto-update=true")
commits=$("${GIT[@]}" -C "$P" rev-list --count HEAD)
upstream_commit two
want=$(git -C "$UP" rev-parse HEAD)
out=$(wiring "$P"); rc=$?
expect "on: exits 0" "$rc"
[ "$(sub_head "$P")" = "$want" ]; expect "on: the pin is the newest upstream commit" $?
[ "$(printf '%s\n' "$out" | grep -c .)" -eq 1 ]; expect "on: exactly one line printed" $?
printf '%s' "$out" | grep -q 'auto-update: moved the pin'; expect "on: the line says the pin moved" $?
printf '%s' "$out" | grep -q 'must commit'; expect "on: the line says a person commits" $?
! printf '%s' "$out" | grep -q 'WARNING'; expect "on: no drift warning" $?
[ "$(tr -d '[:space:]' <"$P/.claude/agent-standards.stamp")" = "$want" ]; expect "on: the stamp matches the new pin" $?
[ "$("${GIT[@]}" -C "$P" rev-list --count HEAD)" = "$commits" ]; expect "on: no commit made" $?
[ -n "$("${GIT[@]}" -C "$P" status --porcelain)" ]; expect "on: the result is left uncommitted" $?
bash "$P/.claude/agent-standards/bin/install.sh" --check "$P" >/dev/null; expect "on: install --check passes" $?
out=$(wiring "$P")
printf '%s' "$out" | grep -q 'uncommitted changes'; expect "on: a second run stops on the uncommitted result" $?

# --- Flag on, already current: silent ----------------------------------------
P=$(new_project current "auto-update=true")
out=$(wiring "$P")
[ -z "$out" ]; expect "current: silent" $?

# --- Flag on, a dirty checkout stops the update -------------------------------
P=$(new_project dirty "auto-update=true")
upstream_commit three
before=$(sub_head "$P")
printf 'scratch\n' >"$P/notes.txt"
out=$(wiring "$P")
[ "$(sub_head "$P")" = "$before" ]; expect "dirty: the pin did not move" $?
printf '%s' "$out" | grep -q 'auto-update skipped: the checkout has uncommitted changes'; expect "dirty: one line says why" $?

# --- Flag on, a failed fetch stops the update ---------------------------------
P=$(new_project nofetch "auto-update=true")
git -C "$P/.claude/agent-standards" remote set-url origin "$TMP/does-not-exist"
before=$(sub_head "$P")
out=$(wiring "$P")
[ "$(sub_head "$P")" = "$before" ]; expect "fetch: the pin did not move" $?
printf '%s' "$out" | grep -q 'auto-update skipped: git fetch failed'; expect "fetch: one line says why" $?

# --- Flag on, a file the installer must not overwrite stops the update --------
P=$(new_project blocked "auto-update=true")
rm "$P/.claude/hooks/vcs-guard.sh"
printf '#!/bin/sh\necho mine\n' >"$P/.claude/hooks/vcs-guard.sh"
"${GIT[@]}" -C "$P" add -A 2>/dev/null
"${GIT[@]}" -C "$P" commit -q -m "Own the guard"
upstream_commit four
before=$(sub_head "$P")
out=$(wiring "$P")
[ "$(sub_head "$P")" = "$before" ]; expect "blocked: the pin did not move" $?
printf '%s' "$out" | grep -q 'auto-update skipped: a file blocks the installer'; expect "blocked: one line says why" $?
grep -q 'echo mine' "$P/.claude/hooks/vcs-guard.sh"; expect "blocked: the file is untouched" $?

# --- Flag on, a pin that is not behind upstream stops the update --------------
P=$(new_project ahead "auto-update=true")
printf 'x\n' >"$P/.claude/agent-standards/local-only.txt"
"${GIT[@]}" -C "$P/.claude/agent-standards" add -A
"${GIT[@]}" -C "$P/.claude/agent-standards" commit -q -m "Local commit"
"${GIT[@]}" -C "$P" add -A 2>/dev/null
"${GIT[@]}" -C "$P" commit -q -m "Pin a local commit"
before=$(sub_head "$P")
upstream_commit five
out=$(wiring "$P")
[ "$(sub_head "$P")" = "$before" ]; expect "diverged: the pin did not move" $?
printf '%s' "$out" | grep -q 'auto-update skipped: the pin'; expect "diverged: one line says why" $?

# --- --ci never updates -------------------------------------------------------
P=$(new_project ci "auto-update=true")
upstream_commit six
before=$(sub_head "$P")
wiring "$P" --ci >/dev/null
[ "$(sub_head "$P")" = "$before" ]; expect "ci: the pin did not move" $?

# --- Another submodule that is empty -------------------------------------------
# A scratch repository plays the second submodule. The file protocol needs an allow switch.
SUBSRC="$TMP/subsrc"
mkdir -p "$SUBSRC"
"${GIT[@]}" -C "$SUBSRC" init -q -b main
printf 'x\n' >"$SUBSRC/lib.txt"
"${GIT[@]}" -C "$SUBSRC" add -A
"${GIT[@]}" -C "$SUBSRC" commit -q -m "Lib"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always

empty_submodule_project() {  # name: a project whose lib/other submodule is registered and empty
    local p
    p=$(new_project "$1" "")
    "${GIT[@]}" -C "$p" submodule add -q "$SUBSRC" lib/other >/dev/null 2>&1
    "${GIT[@]}" -C "$p" commit -q -m "Add the submodule"
    "${GIT[@]}" -C "$p" submodule deinit -q -f lib/other >/dev/null 2>&1
    printf '%s' "$p"
}

P=$(empty_submodule_project subs-heal)
[ ! -f "$P/lib/other/lib.txt" ]; expect "subs: the submodule starts empty" $?
out=$(wiring "$P"); rc=$?
expect "subs: exits 0" "$rc"
[ -f "$P/lib/other/lib.txt" ]; expect "subs: the hook inits the other submodule" $?
[ -z "$out" ]; expect "subs: silent after a good init" $?

P=$(empty_submodule_project subs-fail)
git config -f "$P/.gitmodules" submodule.lib/other.url "$TMP/does-not-exist"
rm -rf "$P/.git/modules/lib/other"
out=$(wiring "$P"); rc=$?
expect "subs fail: exits 0" "$rc"
printf '%s' "$out" | grep -q 'WARNING: these submodules are empty.*lib/other'; expect "subs fail: the warning names the submodule" $?
printf '%s' "$out" | grep -q 'git submodule update --init --recursive'; expect "subs fail: the warning gives the command" $?
out=$(wiring "$P" --ci); rc=$?
[ "$rc" -eq 0 ]; expect "subs fail: --ci passes for an unrelated empty submodule" $?
printf '%s' "$out" | grep -q 'warning: these submodules are empty.*lib/other'; expect "subs fail: --ci warns and names the submodule" $?
! printf '%s' "$out" | grep -q 'check failed'; expect "subs fail: --ci prints no failure" $?

# The submodule the wiring needs stays a hard failure in --ci.
P=$(new_project required-empty "")
rm -rf "$P/.claude/agent-standards"
mkdir "$P/.claude/agent-standards"
out=$(CLAUDE_PROJECT_DIR="$P" bash "$REPO/hooks/check-wiring.sh" --ci 2>&1); rc=$?
[ "$rc" -eq 1 ]; expect "required empty: --ci exits 1" $?
printf '%s' "$out" | grep -q 'the submodule is not checked out'; expect "required empty: the failure names it" $?
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0

# --- hk.pkl: a project with none gets a note, never a failure ------------------
P=$(new_project hk-missing "")
rm "$P/hk.pkl"
out=$(wiring "$P"); rc=$?
expect "hk missing: exits 0" "$rc"
printf '%s' "$out" | grep -q 'NOTE: this project has no hk.pkl.*Git-Hooks-hk.md'; expect "hk missing: the note names the doc" $?
out=$(wiring "$P" --ci); rc=$?
[ "$rc" -eq 0 ]; expect "hk missing: --ci passes" $?
! printf '%s' "$out" | grep -q 'hk.pkl'; expect "hk missing: --ci prints nothing about it" $?
P=$(new_project hk-present "")
out=$(wiring "$P")
! printf '%s' "$out" | grep -q 'hk.pkl'; expect "hk present: no note" $?

# --- A git hook sets GIT_DIR: the check must still read the submodule, not the parent ----
P=$(new_project hook-env "")
OTHER="$TMP/other-repo"   # a repository whose HEAD is not the submodule's commit
"${GIT[@]}" init -q -b main "$OTHER"
"${GIT[@]}" -C "$OTHER" commit -q --allow-empty -m "Another history"
out=$(GIT_DIR="$OTHER/.git" wiring "$P" --ci); rc=$?
[ "$rc" -eq 0 ]; expect "GIT_DIR set by a hook: --ci passes" $?
! printf '%s' "$out" | grep -q 'moved from'; expect "GIT_DIR set by a hook: no false 'moved' report" $?

# --- A wiped .git: one warning, in the fault list ------------------------------
P=$(new_project wiped-git "")
rm -rf "$P/.git"
mkdir -p "$P/.git/objects" "$P/.git/refs"   # empty folders only, as in the fault of issue 408
out=$(wiring "$P"); rc=$?
expect "wiped git: exits 0" "$rc"
printf '%s' "$out" | grep -q 'session start check found'; expect "wiped git: the list header prints" $?
printf '%s' "$out" | grep -q 'no working git repository.*history may have vanished'; expect "wiped git: the warning says the history may have vanished" $?
[ "$(printf '%s\n' "$out" | grep -c 'no working git repository')" -eq 1 ]; expect "wiped git: one warning only" $?
[ "$(printf '%s\n' "$out" | grep -c 'session start check found')" -eq 1 ]; expect "wiped git: one list" $?
out=$(wiring "$P" --ci); rc=$?
! printf '%s' "$out" | grep -q 'session start check'; expect "wiped git: --ci prints no session list" $?
P=$(new_project healthy-git "")
out=$(wiring "$P")
! printf '%s' "$out" | grep -q 'git repository'; expect "healthy git: no git warning" $?

# --- No jq: the list names jq and the install command, and the drift check stays out ----
NOJQ="$TMP/nojq-bin"
mkdir -p "$NOJQ"
for d in "$(dirname "$(command -v git)")" /usr/bin /bin; do
    for f in "$d"/*; do
        n=$(basename "$f")
        [ "$n" = jq ] && continue
        [ -e "$NOJQ/$n" ] || ln -s "$f" "$NOJQ/$n" 2>/dev/null
    done
done
P=$(new_project no-jq "")
printf '\n# old\n' >>"$P/.claude/check-wiring.sh"   # a stale copy, so the drift check has work
out=$(PATH="$NOJQ" PREFLIGHT_PKG=brew CLAUDE_PROJECT_DIR="$P" bash "$P/.claude/agent-standards/hooks/check-wiring.sh" 2>&1); rc=$?
expect "no jq: exits 0" "$rc"
printf '%s' "$out" | grep -q 'jq is not installed. Run: brew install jq'; expect "no jq: names jq and the install command" $?
! printf '%s' "$out" | grep -q 'install: jq is not installed'; expect "no jq: the installer message does not leak" $?
! printf '%s' "$out" | grep -q 'out of date'; expect "no jq: the drift warning is not mixed in" $?
[ "$(printf '%s\n' "$out" | grep -c 'jq is not installed')" -eq 1 ]; expect "no jq: named once" $?
out=$(wiring "$P")
has 'out of date'; expect "with jq: the drift warning prints" $?

# --- --ci fails on real faults only (issue 530) -----------------------------------------
# A stale stamp or a stale copied script is a warning. It fails only when the change moves the pin.
ci_run() { out=$(GITHUB_ACTIONS=true GITHUB_BASE_REF="${2:-}" wiring "$1" --ci); rc=$?; }

P=$(new_project ci-stale-main "")
upstream_commit stale-a
git -C "$P/.claude/agent-standards" pull -q
"${GIT[@]}" -C "$P" add -A 2>/dev/null
"${GIT[@]}" -C "$P" commit -q -m "Bump the pin"
printf '\n# old\n' >>"$P/.claude/check-wiring.sh"
"${GIT[@]}" -C "$P" commit -q -am "Stale copy"
ci_run "$P" ""
[ "$rc" -eq 0 ]; expect "stale, no base: --ci exits 0" $?
has 'warning:'; expect "stale, no base: --ci warns about the drift" $?
has 'stale copy'; expect "stale, no base: the warning names the stale copy" $?
has 'moved from'; expect "stale, no base: the warning names the stale stamp" $?
! has 'check failed'; expect "stale, no base: no failure line" $?
"${GIT[@]}" -C "$P" branch -q pr-same
ci_run "$P" "pr-same"
[ "$rc" -eq 0 ]; expect "stale, pin unchanged against the base: --ci exits 0" $?

P=$(new_project ci-pin-moved "")
"${GIT[@]}" -C "$P" branch -q base-ref
upstream_commit stale-b
git -C "$P/.claude/agent-standards" pull -q
"${GIT[@]}" -C "$P" add -A 2>/dev/null
"${GIT[@]}" -C "$P" commit -q -m "Bump the pin only"
ci_run "$P" "base-ref"
[ "$rc" -eq 1 ]; expect "pin moved, stamp stale: --ci exits 1" $?
has 'moved from'; expect "pin moved, stamp stale: the failure names the stale stamp" $?
bash "$P/.claude/agent-standards/bin/install.sh" "$P" >/dev/null
"${GIT[@]}" -C "$P" add -A 2>/dev/null
"${GIT[@]}" -C "$P" commit -q -m "Install"
ci_run "$P" "base-ref"
[ "$rc" -eq 0 ]; expect "pin moved, install done: --ci exits 0" $?

P=$(new_project ci-dangling "")
ln -s "$P/.claude/agent-standards/no-such-skill" "$P/.claude/skills/ghost"
ci_run "$P" ""
[ "$rc" -eq 1 ]; expect "dangling symlink: --ci exits 1" $?
has 'symlinks dangle'; expect "dangling symlink: the failure names it" $?

P=$(new_project ci-nogate "")
printf '# Project\n\n@.claude/agent-standards/CLAUDE.md\n' >"$P/CLAUDE.md"
ci_run "$P" ""
[ "$rc" -eq 1 ]; expect "no quality gate: --ci exits 1" $?
has 'Quality gate'; expect "no quality gate: the failure names it" $?
printf '# Project\n\n@.claude/agent-standards/CLAUDE.md\n\n## Quality gate\n' >"$P/CLAUDE.md"
ci_run "$P" ""
[ "$rc" -eq 0 ]; expect "quality gate present: --ci exits 0" $?

echo "check-wiring.test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
