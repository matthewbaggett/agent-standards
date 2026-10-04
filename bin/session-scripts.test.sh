#!/usr/bin/env bash
# Test for the session scripts: bin/refresh-main.sh, bin/reap-stacks.sh, bin/headroom.sh, and
# bin/stop-stack.sh. It also checks that bin/install.sh wires them into a consuming project.
# Run it from anywhere:  bin/session-scripts.test.sh
#
# Docker is a fake `docker` on PATH, so the test needs no daemon. Needs jq, git, and tar.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

for tool in jq git tar; do
    command -v "$tool" >/dev/null 2>&1 || { echo "session-scripts.test: $tool is not installed" >&2; exit 2; }
done

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(cd "$(mktemp -d)" && pwd -P)   # git reports real paths, so the test uses real paths
trap 'rm -rf "$TMP"' EXIT

GIT=(git -c user.name=test -c user.email=test@example.invalid)
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# --- A fake docker ---------------------------------------------------------
# `docker ps -q` prints the ids. `docker ps --format` prints the lines of $FAKE_PS as they are.
# `docker stop` appends its arguments to $FAKE_LOG.
mkdir -p "$TMP/fakebin"
cat >"$TMP/fakebin/docker" <<'EOF'
#!/usr/bin/env bash
case $1 in
    info) exit 0 ;;
    ps)
        case " $* " in
            *" -q "*) cut -d' ' -f1 "$FAKE_PS" ;;
            *) cat "$FAKE_PS" ;;
        esac ;;
    stop) shift; echo "stop $*" >>"$FAKE_LOG" ;;
esac
exit 0
EOF
chmod +x "$TMP/fakebin/docker"
export FAKE_PS="$TMP/ps.txt" FAKE_LOG="$TMP/docker.log"
: >"$FAKE_PS"
: >"$FAKE_LOG"
WITH_DOCKER="$TMP/fakebin:$PATH"

run() {  # script, cwd, [extra json]: run a hook with the hook JSON on stdin
    printf '{"cwd":"%s"%s}' "$2" "${3:+,$3}" | "$REPO/bin/$1.sh"
}

# --- Every script exits 0 and stays quiet where nothing applies ---------------
mkdir -p "$TMP/plain"
for s in heal-main refresh-main reap-stacks headroom stop-stack; do
    out=$(run "$s" "$TMP/plain" 2>&1); rc=$?
    expect "$s: exits 0 outside a git repository" "$rc"
    [ -z "$out" ]; expect "$s: silent outside a git repository" $?
    out=$("$REPO/bin/$s.sh" </dev/null 2>&1); rc=$?
    expect "$s: exits 0 with empty stdin" "$rc"
    out=$(printf 'not json' | "$REPO/bin/$s.sh" 2>&1); rc=$?
    expect "$s: exits 0 with bad JSON" "$rc"
done

# --- refresh-main.sh -------------------------------------------------------
new_origin() {  # name: a bare origin with one commit on main, plus a checkout of it
    git init -q --bare -b main "$TMP/$1.git"
    git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null
    "${GIT[@]}" -C "$TMP/$1" checkout -q -b main 2>/dev/null
    echo one >"$TMP/$1/f"
    "${GIT[@]}" -C "$TMP/$1" add f
    "${GIT[@]}" -C "$TMP/$1" commit -q -m one
    git -C "$TMP/$1" push -q origin main 2>/dev/null
}
push_ahead() {  # name: another clone pushes a second commit
    git clone -q "$TMP/$1.git" "$TMP/$1-other" 2>/dev/null
    echo two >"$TMP/$1-other/g"
    "${GIT[@]}" -C "$TMP/$1-other" add g
    "${GIT[@]}" -C "$TMP/$1-other" commit -q -m two
    git -C "$TMP/$1-other" push -q origin main 2>/dev/null
}

new_origin behind
push_ahead behind
out=$(run refresh-main "$TMP/behind" 2>&1); rc=$?
expect "refresh-main: exits 0 when behind" "$rc"
[ "$(git -C "$TMP/behind" rev-parse main)" = "$(git -C "$TMP/behind-other" rev-parse main)" ]; expect "refresh-main: fast-forwards a clean checkout" $?
printf '%s' "$out" | grep -q 'moved to'; expect "refresh-main: says that main moved" $?
[ -f "$TMP/behind/g" ]; expect "refresh-main: updates the working tree" $?
out=$(run refresh-main "$TMP/behind" 2>&1)
[ -z "$out" ]; expect "refresh-main: silent when already level" $?

new_origin dirty
push_ahead dirty
echo change >>"$TMP/dirty/f"
before=$(git -C "$TMP/dirty" rev-parse main)
out=$(run refresh-main "$TMP/dirty" 2>&1); rc=$?
expect "refresh-main: exits 0 with local changes" "$rc"
[ "$(git -C "$TMP/dirty" rev-parse main)" = "$before" ]; expect "refresh-main: leaves a dirty checkout alone" $?
printf '%s' "$out" | grep -q 'local changes'; expect "refresh-main: says why it stopped" $?

new_origin diverged
push_ahead diverged
echo local >"$TMP/diverged/h"
"${GIT[@]}" -C "$TMP/diverged" add h
"${GIT[@]}" -C "$TMP/diverged" commit -q -m local
before=$(git -C "$TMP/diverged" rev-parse main)
out=$(run refresh-main "$TMP/diverged" 2>&1); rc=$?
expect "refresh-main: exits 0 when diverged" "$rc"
[ "$(git -C "$TMP/diverged" rev-parse main)" = "$before" ]; expect "refresh-main: never rewrites a diverged branch" $?

new_origin worktree
push_ahead worktree
"${GIT[@]}" -C "$TMP/worktree" checkout -q -b topic
out=$(run refresh-main "$TMP/worktree" 2>&1); rc=$?
expect "refresh-main: exits 0 with main not checked out" "$rc"
[ "$(git -C "$TMP/worktree" rev-parse main)" = "$(git -C "$TMP/worktree-other" rev-parse main)" ]; expect "refresh-main: moves main by ref when another branch is checked out" $?

mkdir -p "$TMP/noorigin" && git init -q "$TMP/noorigin"
out=$(run refresh-main "$TMP/noorigin" 2>&1); rc=$?
expect "refresh-main: exits 0 with no origin" "$rc"
[ -z "$out" ]; expect "refresh-main: silent with no origin" $?

# --- heal-main.sh ----------------------------------------------------------
export CLAUDE_CONFIG_DIR="$TMP/cfg"
mkdir -p "$CLAUDE_CONFIG_DIR/projects"
new_topic() {  # name: a checkout on a pushed branch "topic" with one commit
    new_origin "$1"
    "${GIT[@]}" -C "$TMP/$1" checkout -q -b topic
    echo topic >"$TMP/$1/t"
    "${GIT[@]}" -C "$TMP/$1" add t
    "${GIT[@]}" -C "$TMP/$1" commit -q -m topic
    git -C "$TMP/$1" push -q -u origin topic 2>/dev/null
}
land() { git -C "$TMP/$1" push -q origin topic:main 2>/dev/null; }  # the PR merges
branch_of() { git -C "$TMP/$1" branch --show-current; }

new_topic healed
land healed
out=$(run heal-main "$TMP/healed" 2>&1); rc=$?
expect "heal-main: exits 0 on a landed branch" "$rc"
[ "$(branch_of healed)" = main ]; expect "heal-main: returns a clean checkout to main" $?
[ -f "$TMP/healed/t" ]; expect "heal-main: fast-forwards main to origin" $?
git -C "$TMP/healed" rev-parse --verify --quiet refs/heads/topic >/dev/null; expect "heal-main: keeps the landed branch" $?
printf '%s' "$out" | grep -q "left 'topic' for 'main'"; expect "heal-main: says that it switched" $?
out=$(run heal-main "$TMP/healed" 2>&1)
[ -z "$out" ]; expect "heal-main: silent once on main" $?

new_topic dirtyland
land dirtyland
echo change >>"$TMP/dirtyland/f"
out=$(run heal-main "$TMP/dirtyland" 2>&1); rc=$?
expect "heal-main: exits 0 with local changes" "$rc"
[ "$(branch_of dirtyland)" = topic ]; expect "heal-main: leaves a dirty checkout on its branch" $?
printf '%s' "$out" | grep -q 'local changes'; expect "heal-main: says that local changes stopped it" $?

new_topic closed
git -C "$TMP/closed" push -q origin --delete topic 2>/dev/null
out=$(run heal-main "$TMP/closed" 2>&1)
[ "$(branch_of closed)" = main ]; expect "heal-main: switches when the upstream is gone" $?
git -C "$TMP/closed" rev-parse --verify --quiet refs/heads/topic >/dev/null; expect "heal-main: keeps a branch whose PR closed" $?

new_topic wip
echo more >"$TMP/wip/u"
"${GIT[@]}" -C "$TMP/wip" add u
"${GIT[@]}" -C "$TMP/wip" commit -q -m unpushed
out=$(run heal-main "$TMP/wip" 2>&1)
[ "$(branch_of wip)" = topic ]; expect "heal-main: leaves a live branch with unpushed commits" $?
printf '%s' "$out" | grep -q 'commits that origin lacks'; expect "heal-main: says why it left unpushed commits" $?

new_topic pushed
out=$(run heal-main "$TMP/pushed" 2>&1)
[ "$(branch_of pushed)" = topic ] && [ -z "$out" ]; expect "heal-main: silent on a live branch that is pushed" $?

new_topic live
land live
enc=$(printf '%s' "$TMP/live" | sed 's/[^A-Za-z0-9]/-/g')
mkdir -p "$CLAUDE_CONFIG_DIR/projects/$enc"
: >"$CLAUDE_CONFIG_DIR/projects/$enc/other-session.jsonl"
out=$(run heal-main "$TMP/live" '"session_id":"mine"' 2>&1)
[ "$(branch_of live)" = topic ]; expect "heal-main: never acts on a checkout with a live session" $?
printf '%s' "$out" | grep -q 'live session'; expect "heal-main: says that a live session stopped it" $?
rm "$CLAUDE_CONFIG_DIR/projects/$enc/other-session.jsonl"
: >"$CLAUDE_CONFIG_DIR/projects/$enc/mine.jsonl"
run heal-main "$TMP/live" '"session_id":"mine"' >/dev/null 2>&1
[ "$(branch_of live)" = main ]; expect "heal-main: the starting session's own transcript does not count" $?

new_topic fromwt
land fromwt
"${GIT[@]}" -C "$TMP/fromwt" worktree add -q -b other "$TMP/fromwt-wt" origin/main 2>/dev/null
run heal-main "$TMP/fromwt-wt" >/dev/null 2>&1
[ "$(branch_of fromwt)" = main ]; expect "heal-main: heals the main checkout from a linked worktree" $?

new_topic held
land held
"${GIT[@]}" -C "$TMP/held" worktree add -q "$TMP/held-wt" main 2>/dev/null
out=$(run heal-main "$TMP/held" 2>&1)
[ "$(branch_of held)" = topic ]; expect "heal-main: stays put when main is checked out elsewhere" $?
printf '%s' "$out" | grep -q 'another worktree'; expect "heal-main: says that main is checked out elsewhere" $?

# --- reap-stacks.sh --------------------------------------------------------
mkdir -p "$TMP/proj/scripts/worktree" && git init -q "$TMP/proj"
out=$(run reap-stacks "$TMP/proj" 2>&1); rc=$?
expect "reap-stacks: exits 0 with no fleet script" "$rc"
[ -z "$out" ]; expect "reap-stacks: silent with no fleet script" $?

cat >"$TMP/proj/scripts/worktree/fleet.sh" <<EOF
#!/usr/bin/env bash
echo "\$*" >"$TMP/fleet.args"
exit 3
EOF
chmod +x "$TMP/proj/scripts/worktree/fleet.sh"
run reap-stacks "$TMP/proj" >/dev/null 2>&1; rc=$?
expect "reap-stacks: exits 0 when the fleet script fails" "$rc"
[ "$(cat "$TMP/fleet.args")" = "reap --quiet --keep $TMP/proj" ]; expect "reap-stacks: passes reap --quiet --keep <cwd>" $?
rm -f "$TMP/fleet.args"
chmod -x "$TMP/proj/scripts/worktree/fleet.sh"
run reap-stacks "$TMP/proj" >/dev/null 2>&1
[ ! -e "$TMP/fleet.args" ]; expect "reap-stacks: skips a fleet script that cannot run" $?
cat >"$TMP/custom.sh" <<EOF
#!/usr/bin/env bash
echo custom >"$TMP/custom.ran"
EOF
chmod +x "$TMP/custom.sh"
SESSION_FLEET_SCRIPT="$TMP/custom.sh" run reap-stacks "$TMP/plain" >/dev/null 2>&1
[ -e "$TMP/custom.ran" ]; expect "reap-stacks: runs \$SESSION_FLEET_SCRIPT" $?

# --- headroom.sh -----------------------------------------------------------
mkdir -p "$TMP/hr/.claude/worktrees/a" "$TMP/hr/.claude/worktrees/b" && git init -q "$TMP/hr"
printf 'c1 /x\nc2 /y\n' >"$FAKE_PS"
out=$(PATH=$WITH_DOCKER HEADROOM_MAX_STACKS=3 run headroom "$TMP/hr" 2>&1); rc=$?
expect "headroom: exits 0 below the thresholds" "$rc"
[ -z "$out" ]; expect "headroom: silent below the thresholds" $?
out=$(PATH=$WITH_DOCKER HEADROOM_MAX_STACKS=2 run headroom "$TMP/hr" 2>&1); rc=$?
expect "headroom: exits 0 above the stack threshold" "$rc"
printf '%s' "$out" | grep -q '2 worktrees'; expect "headroom: warns on the stack count" $?
out=$(PATH=$WITH_DOCKER HEADROOM_MAX_CONTAINERS=2 run headroom "$TMP/hr" 2>&1)
printf '%s' "$out" | grep -q '2 containers'; expect "headroom: warns on the container count" $?
out=$(PATH=$WITH_DOCKER HEADROOM_MAX_STACKS=abc run headroom "$TMP/hr" 2>&1); rc=$?
expect "headroom: exits 0 on a bad threshold" "$rc"
[ -z "$out" ]; expect "headroom: silent on a bad threshold" $?
mkdir -p "$TMP/nodocker"
for t in bash git jq cat dirname; do ln -sf "$(command -v $t)" "$TMP/nodocker/$t"; done
out=$(PATH="$TMP/nodocker" HEADROOM_MAX_STACKS=1 run headroom "$TMP/hr" 2>&1); rc=$?
expect "headroom: exits 0 with no docker" "$rc"
[ -z "$out" ]; expect "headroom: silent with no docker" $?

# --- stop-stack.sh ---------------------------------------------------------
mkdir -p "$TMP/ss/.claude/worktrees/feat/sub" "$TMP/ss/.claude/worktrees/other" && git init -q "$TMP/ss"
printf 'in1 %s\nin2 %s/sub\nout1 %s\nout2 %s\nmain1 %s\n' \
    "$TMP/ss/.claude/worktrees/feat" "$TMP/ss/.claude/worktrees/feat" \
    "$TMP/ss/.claude/worktrees/other" "$TMP/ss/.claude/worktrees/feat-two" "$TMP/ss" >"$FAKE_PS"

: >"$FAKE_LOG"
PATH=$WITH_DOCKER run stop-stack "$TMP/ss/.claude/worktrees/feat/sub" '"reason":"logout"' >/dev/null 2>&1; rc=$?
expect "stop-stack: exits 0" "$rc"
[ "$(cat "$FAKE_LOG")" = "stop in1 in2" ]; expect "stop-stack: stops only this worktree's containers" $?

: >"$FAKE_LOG"
PATH=$WITH_DOCKER run stop-stack "$TMP/ss/.claude/worktrees/feat" '"reason":"clear"' >/dev/null 2>&1
[ ! -s "$FAKE_LOG" ]; expect "stop-stack: leaves the stack running on /clear" $?

PATH=$WITH_DOCKER run stop-stack "$TMP/ss" '"reason":"logout"' >/dev/null 2>&1
[ ! -s "$FAKE_LOG" ]; expect "stop-stack: leaves the main checkout's stack alone" $?

: >"$FAKE_PS"
out=$(PATH=$WITH_DOCKER run stop-stack "$TMP/ss/.claude/worktrees/feat" 2>&1); rc=$?
expect "stop-stack: exits 0 with no containers" "$rc"
[ -z "$out" ] && [ ! -s "$FAKE_LOG" ]; expect "stop-stack: silent with no containers" $?

out=$(PATH="$TMP/nodocker" run stop-stack "$TMP/ss/.claude/worktrees/feat" 2>&1); rc=$?
expect "stop-stack: exits 0 with no docker" "$rc"
[ -z "$out" ]; expect "stop-stack: silent with no docker" $?

# --- No script names a project, a compose file, or a port --------------------
# Comment lines may name the source repo. Code lines may not.
! cat "$REPO"/bin/heal-main.sh "$REPO"/bin/refresh-main.sh "$REPO"/bin/reap-stacks.sh "$REPO"/bin/headroom.sh "$REPO"/bin/stop-stack.sh \
    | grep -v '^[[:space:]]*#' | grep -Eiq 'someones|devspace|docker-compose|compose\.ya?ml|75[0-9][0-9]|78[0-9][0-9]'
expect "no hard-coded project, compose name, or port" $?

# --- The installer wires them into a consuming project -----------------------
P="$TMP/consumer"
mkdir -p "$P/.claude/agent-standards"
git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$P/.claude/agent-standards" -xf -
"${GIT[@]}" -C "$P/.claude/agent-standards" init -q -b main
"${GIT[@]}" -C "$P/.claude/agent-standards" add -A
"${GIT[@]}" -C "$P/.claude/agent-standards" commit -q -m "Copy the standards"
bash "$P/.claude/agent-standards/bin/install.sh" "$P" >/dev/null; rc=$?
expect "install: exits 0" "$rc"
for h in heal-main refresh-main reap-stacks headroom stop-stack; do
    [ -L "$P/.claude/hooks/$h.sh" ] && [ -x "$P/.claude/hooks/$h.sh" ]; expect "install: links and can run $h.sh" $?
    [ "$(readlink "$P/.claude/hooks/$h.sh")" = "../agent-standards/bin/$h.sh" ]; expect "install: $h.sh points into the submodule" $?
    jq -e --arg h "$h.sh" '[.hooks.SessionStart[]?.hooks[].command] | any(endswith($h))' "$P/.claude/settings.json" >/dev/null \
        || jq -e --arg h "$h.sh" '[.hooks.SessionEnd[]?.hooks[].command] | any(endswith($h))' "$P/.claude/settings.json" >/dev/null
    expect "install: settings.json registers $h.sh" $?
done
jq -e '[.hooks.SessionEnd[].hooks[].command] | any(endswith("stop-stack.sh"))' "$P/.claude/settings.json" >/dev/null; expect "install: stop-stack.sh runs on SessionEnd" $?
! jq -e '[.hooks.SessionStart[].hooks[].command] | any(endswith("stop-stack.sh"))' "$P/.claude/settings.json" >/dev/null; expect "install: stop-stack.sh stays off SessionStart" $?
jq -e '[.hooks.SessionStart[].hooks[] | select(.timeout == null)] | length == 0' "$P/.claude/settings.json" >/dev/null; expect "install: every SessionStart hook has a timeout" $?
bash "$P/.claude/agent-standards/bin/install.sh" --check "$P" >/dev/null; expect "install: --check passes after install" $?
before=$(cat "$P/.claude/settings.json")
bash "$P/.claude/agent-standards/bin/install.sh" "$P" >/dev/null
[ "$before" = "$(cat "$P/.claude/settings.json")" ]; expect "install: a second run changes nothing" $?
rm "$P/.claude/hooks/headroom.sh"
out=$(bash "$P/.claude/agent-standards/bin/install.sh" --check "$P"); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'headroom.sh is missing'; expect "install: --check names a missing session link" $?

# --- This repo's own settings.json runs them -----------------------------------
for h in heal-main refresh-main reap-stacks headroom; do
    jq -e --arg h "$h.sh" '[.hooks.SessionStart[].hooks[].command] | any(endswith($h))' "$REPO/.claude/settings.json" >/dev/null; expect "own settings: $h.sh on SessionStart" $?
done
jq -e '[.hooks.SessionEnd[].hooks[].command] | any(endswith("stop-stack.sh"))' "$REPO/.claude/settings.json" >/dev/null; expect "own settings: stop-stack.sh on SessionEnd" $?

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
