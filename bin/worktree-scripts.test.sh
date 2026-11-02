#!/usr/bin/env bash
# Test for the worktree scripts: bin/worktree-common.sh, bin/worktree-create.sh,
# bin/worktree-remove.sh, and bin/worktree-fleet.sh. It also checks that bin/reap-stacks.sh finds
# the fleet script, and that bin/install.sh wires the four scripts into a consuming project.
# Run it from anywhere:  bin/worktree-scripts.test.sh
#
# Docker is a fake `docker` on PATH, so the test needs no daemon. Needs jq, git, and tar.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

for tool in jq git tar; do
    command -v "$tool" >/dev/null 2>&1 || { echo "worktree-scripts.test: $tool is not installed" >&2; exit 2; }
done

# The scripts find the project from CLAUDE_PROJECT_DIR, else from the cwd. Every call below runs
# in a temporary repository, so a stray value here must never point them at a real checkout.
unset CLAUDE_PROJECT_DIR

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(cd "$(mktemp -d)" && pwd -P)   # git reports real paths, so the test uses real paths
trap 'rm -rf "$TMP"' EXIT

GIT=(git -c user.name=test -c user.email=test@example.invalid)
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() { if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi; }

# --- A fake docker ---------------------------------------------------------
# $FAKE_PROJECTS holds the lines that the project listing prints:
#   <project> TAB <working_dir> TAB <state>
# `docker ps -q` and `-aq` print one id for each project named in $FAKE_LIVE. Every other call
# appends its arguments to $FAKE_LOG, and `docker info` exits $FAKE_INFO_RC.
mkdir -p "$TMP/fakebin"
cat >"$TMP/fakebin/docker" <<'EOF'
#!/usr/bin/env bash
case $1 in
    info) exit "${FAKE_INFO_RC:-0}" ;;
    ps)
        case " $* " in
            *"{{.Label"*) cat "$FAKE_PROJECTS" ;;
            *"{{.CreatedAt}}"*) echo "2020-01-01 00:00:00 +0000 UTC" ;;
            *" -q "* | *" -aq "*)
                for a in "$@"; do
                    case $a in label=com.docker.compose.project=*)
                        p=${a#label=com.docker.compose.project=}
                        case " ${FAKE_LIVE:-} " in *" $p "*) echo "cid-$p" ;; esac ;;
                    esac
                done ;;
        esac ;;
    *) echo "$*" >>"$FAKE_LOG" ;;
esac
exit 0
EOF
chmod +x "$TMP/fakebin/docker"
export FAKE_PROJECTS="$TMP/projects.txt" FAKE_LOG="$TMP/docker.log" FAKE_LIVE=""
: >"$FAKE_PROJECTS"
: >"$FAKE_LOG"
WITH_DOCKER="$TMP/fakebin:$PATH"

# A PATH with git and jq but no docker.
mkdir -p "$TMP/nodocker"
for t in bash git jq cat dirname basename mktemp rm awk sed cut sort tr mv cp ln mkdir date stat head tail xargs uname env readlink; do
    p=$(command -v "$t") && ln -sf "$p" "$TMP/nodocker/$t"
done
NO_DOCKER="$TMP/nodocker"

new_origin() {  # name: a bare origin with one commit on main, plus a checkout of it
    git init -q --bare -b main "$TMP/$1.git"
    git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null
    "${GIT[@]}" -C "$TMP/$1" checkout -q -b main 2>/dev/null
    echo one >"$TMP/$1/f"
    "${GIT[@]}" -C "$TMP/$1" add f
    "${GIT[@]}" -C "$TMP/$1" commit -q -m one
    git -C "$TMP/$1" push -q origin main 2>/dev/null
}
CREATE=$REPO/bin/worktree-create.sh
REMOVE=$REPO/bin/worktree-remove.sh
FLEET=$REPO/bin/worktree-fleet.sh

# --- Every script exits 0 or fails cleanly where nothing applies -------------------
mkdir -p "$TMP/plain"
out=$(cd "$TMP/plain" && "$FLEET" reap --quiet </dev/null 2>&1); rc=$?
expect "fleet: reap --quiet exits 0 outside a git repository" "$rc"
[ -z "$out" ]; expect "fleet: reap --quiet is silent outside a git repository" $?
out=$(cd "$TMP/plain" && "$FLEET" list 2>&1); rc=$?
[ "$rc" -ne 0 ]; expect "fleet: list fails outside a git repository" $?
out=$(cd "$TMP/plain" && "$CREATE" demo 2>&1); rc=$?
[ "$rc" -ne 0 ]; expect "create: fails outside a git repository" $?
out=$("$REMOVE" "$TMP/plain" 2>&1); rc=$?
[ "$rc" -ne 0 ]; expect "remove: fails on a path outside a git repository" $?
out=$("$CREATE" </dev/null 2>&1); rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q usage; expect "create: prints usage with no name" $?

# --- worktree-common.sh --------------------------------------------------------
# shellcheck source=bin/worktree-common.sh
. "$REPO/bin/worktree-common.sh"
[ "$(slugify 'Fix: The  Big_Bug!')" = fix-the-big-bug ]; expect "common: slugify collapses and trims" $?
mkdir -p "$TMP/cs"
! has_compose_stack "$TMP/cs"; expect "common: no compose file means no stack" $?
: >"$TMP/cs/compose.yaml"
has_compose_stack "$TMP/cs"; expect "common: compose.yaml means a stack" $?
is_edge_project shared-edge; expect "common: *-edge is infrastructure" $?
! is_edge_project web; expect "common: other names are stacks" $?
WORKTREE_EDGE_PROJECTS="proxy gate" is_edge_project gate; expect "common: \$WORKTREE_EDGE_PROJECTS names infrastructure" $?
p1=$(worktree_port feature/a "$TMP/cs" app)
p2=$(worktree_port feature/a "$TMP/cs" app)
[ "$p1" = "$p2" ] && [ "$p1" -ge 7510 ] && [ "$p1" -le 7899 ]; expect "common: a port is stable and in range" $?
p3=$(worktree_port feature/a "$TMP/cs" app "$p1")
[ "$p3" != "$p1" ]; expect "common: a port skips one already handed out" $?
p4=$(WORKTREE_PORT_MIN=9000 WORKTREE_PORT_MAX=9000 worktree_port feature/a "$TMP/cs" app)
[ "$p4" = 9000 ]; expect "common: the port range is configurable" $?

# --- create ---------------------------------------------------------------------
new_origin proj
out=$(cd "$TMP/proj" && PATH=$NO_DOCKER "$CREATE" "login bug" 2>"$TMP/create.err"); rc=$?
expect "create: exits 0 on a plain project" "$rc"
[ "$out" = "$TMP/proj/.claude/worktrees/login-bug" ]; expect "create: stdout is the worktree path and nothing else" $?
[ "$(git -C "$out" rev-parse --abbrev-ref HEAD)" = fix/login-bug ]; expect "create: names the branch <type>/<description>" $?
[ "$(git -C "$out" rev-parse HEAD)" = "$(git -C "$TMP/proj" rev-parse origin/main)" ]; expect "create: cuts from origin's default branch" $?
[ ! -e "$out/.claude/settings.local.json" ]; expect "create: assigns no port with no compose file" $?

# A stale directory with the same name pushes the new worktree to a numbered directory.
mkdir -p "$TMP/proj/.claude/worktrees/stale-name"
out2=$(cd "$TMP/proj" && PATH=$NO_DOCKER "$CREATE" "chore/stale-name" 2>/dev/null)
[ "$out2" = "$TMP/proj/.claude/worktrees/stale-name-2" ] && [ -d "$out2" ]; expect "create: numbers a directory on collision" $?
(cd "$TMP/proj" && PATH=$NO_DOCKER "$CREATE" "login bug") >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ]; expect "create: fails on a branch that another worktree has checked out" $?

# The hook form reads JSON on stdin. A compose file, a link file, and a setup script all apply.
new_origin stack
: >"$TMP/stack/compose.yaml"
echo 'FOO=1' >"$TMP/stack/.env.local"
"${GIT[@]}" -C "$TMP/stack" add compose.yaml
"${GIT[@]}" -C "$TMP/stack" commit -q -m compose
git -C "$TMP/stack" push -q origin main 2>/dev/null
cat >"$TMP/stack/setup.sh" <<'EOF'
#!/usr/bin/env bash
echo "$WORKTREE_BRANCH" >"$WORKTREE_PATH/setup.ran"
EOF
chmod +x "$TMP/stack/setup.sh"
out=$(cd "$TMP/stack" && printf '{"name":"feature/add-search","cwd":"%s"}' "$TMP/stack" \
    | PATH=$NO_DOCKER WORKTREE_LINK_FILES=".env.local" WORKTREE_SETUP_SCRIPT="$TMP/stack/setup.sh" "$CREATE" 2>"$TMP/create.err"); rc=$?
expect "create: exits 0 with JSON on stdin" "$rc"
[ "$out" = "$TMP/stack/.claude/worktrees/add-search" ]; expect "create: the hook form prints the path" $?
[ "$(git -C "$out" rev-parse --abbrev-ref HEAD)" = feature/add-search ]; expect "create: keeps a conforming branch name" $?
S="$out/.claude/settings.local.json"
jq -e --arg p "$(jq -r .env.APP_PORT "$S")" '.env.APP_PORT == $p and (.env.APP_PORT | tonumber) >= 7510' "$S" >/dev/null; expect "create: records a port with a compose file" $?
[ "$(jq -r .env.COMPOSE_PROJECT_NAME "$S")" = add-search ]; expect "create: records the compose project name" $?
[ -L "$out/.env.local" ] && [ "$(cat "$out/.env.local")" = FOO=1 ]; expect "create: links \$WORKTREE_LINK_FILES to the main checkout" $?
[ "$(cat "$out/setup.ran")" = feature/add-search ]; expect "create: runs the setup script with WORKTREE_BRANCH" $?

SF="$TMP/stack/.agent-standards-state.yml"
[ -f "$SF" ] && grep -q '^schema_version: 1$' "$SF"; expect "create: makes the project state file in the main checkout" $?
[ -L "$out/.agent-standards-state.yml" ] && [ "$(readlink "$out/.agent-standards-state.yml")" = "$SF" ]; expect "create: links the project state file into the worktree" $?
grep -qxF '/.agent-standards-state.yml' "$TMP/stack/.git/info/exclude"; expect "create: excludes the project state file from git" $?
! git -C "$out" status --porcelain | grep -q agent-standards-state; expect "create: git ignores the state link in the worktree" $?
[ -L "$TMP/proj/.claude/worktrees/stale-name-2/.agent-standards-state.yml" ]; expect "create: links the state file on a plain project too" $?

out3=$(cd "$TMP/stack" && PATH=$NO_DOCKER WORKTREE_PORT_VAR=WEB_PORT "$CREATE" "feature/other" 2>/dev/null)
jq -e '.env.WEB_PORT != null and .env.APP_PORT == null' "$out3/.claude/settings.local.json" >/dev/null; expect "create: \$WORKTREE_PORT_VAR names the port variable" $?
[ "$(jq -r .env.WEB_PORT "$out3/.claude/settings.local.json")" != "$(jq -r .env.APP_PORT "$S")" ]; expect "create: sibling worktrees get different ports" $?

printf '#!/usr/bin/env bash\nexit 4\n' >"$TMP/stack/bad-setup.sh"
chmod +x "$TMP/stack/bad-setup.sh"
(cd "$TMP/stack" && PATH=$NO_DOCKER WORKTREE_SETUP_SCRIPT="$TMP/stack/bad-setup.sh" "$CREATE" "feature/broken-setup") >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && [ -d "$TMP/stack/.claude/worktrees/broken-setup" ]; expect "create: a failed setup script fails the run and keeps the worktree" $?

# Resume a branch that outlived its worktree.
git -C "$TMP/proj" worktree remove --force "$TMP/proj/.claude/worktrees/login-bug"
out4=$(cd "$TMP/proj" && PATH=$NO_DOCKER "$CREATE" "fix/login-bug" 2>/dev/null); rc=$?
expect "create: resumes an existing branch" "$rc"
[ "$(git -C "$out4" rev-parse --abbrev-ref HEAD)" = fix/login-bug ]; expect "create: the resumed worktree is on that branch" $?

# --- pr -------------------------------------------------------------------------
PRW=$REPO/bin/worktree-pr.sh
out=$("$PRW" </dev/null 2>&1); rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q usage; expect "pr: prints usage with no branch" $?
out=$(cd "$TMP/plain" && "$PRW" feat/x 2>&1); rc=$?
[ "$rc" -ne 0 ]; expect "pr: fails outside a git repository" $?

# A project with a submodule, and a pull request branch that origin holds under a name that
# worktree-create.sh would rewrite.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
git init -q -b main "$TMP/subsrc"
echo s >"$TMP/subsrc/s"
"${GIT[@]}" -C "$TMP/subsrc" add s
"${GIT[@]}" -C "$TMP/subsrc" commit -q -m sub
new_origin prp
"${GIT[@]}" -C "$TMP/prp" submodule add -q "$TMP/subsrc" libs/sub 2>/dev/null
"${GIT[@]}" -C "$TMP/prp" commit -q -m "add submodule"
git -C "$TMP/prp" push -q origin main 2>/dev/null
"${GIT[@]}" -C "$TMP/prp" submodule update --init -q 2>/dev/null
"${GIT[@]}" -C "$TMP/prp" checkout -q -b feat/pr-branch
echo pr >"$TMP/prp/pr"
"${GIT[@]}" -C "$TMP/prp" add pr
"${GIT[@]}" -C "$TMP/prp" commit -q -m "pr work"
git -C "$TMP/prp" push -q origin feat/pr-branch 2>/dev/null
"${GIT[@]}" -C "$TMP/prp" checkout -q main
"${GIT[@]}" -C "$TMP/prp" branch -q -D feat/pr-branch

out=$(cd "$TMP/prp" && "$PRW" feat/nothing-here 2>&1); rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "no branch"; expect "pr: fails when origin lacks the branch" $?
out=$(cd "$TMP/prp" && "$PRW" feat/pr-branch 2>"$TMP/pr.err"); rc=$?
expect "pr: exits 0 on a pull request branch" "$rc"
[ "$out" = "$TMP/prp/.claude/worktrees/pr-feat-pr-branch" ]; expect "pr: stdout is the worktree path and nothing else" $?
[ "$(git -C "$out" rev-parse --abbrev-ref HEAD)" = feat/pr-branch ]; expect "pr: keeps the branch name as given" $?
[ "$(git -C "$out" rev-parse HEAD)" = "$(git -C "$TMP/prp" rev-parse origin/feat/pr-branch)" ]; expect "pr: starts at the head of origin's branch" $?
[ -f "$out/libs/sub/s" ]; expect "pr: initialises the submodule" $?
grep -q "$TMP/prp" "$(git -C "$out/libs/sub" rev-parse --absolute-git-dir)/objects/info/alternates" 2>/dev/null; expect "pr: the submodule borrows objects from the main checkout" $?
grep -q PHPStan "$TMP/pr.err"; expect "pr: says that PHPStan needs the primary worktree" $?
out2=$(cd "$TMP/prp" && "$PRW" feat/pr-branch 2>/dev/null); rc=$?
[ "$rc" -ne 0 ]; expect "pr: fails when another worktree holds the branch" $?
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0

# --- remove ---------------------------------------------------------------------
out=$("$REMOVE" "$TMP/proj" </dev/null 2>&1); rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'refusing'; expect "remove: refuses the main checkout" $?
out=$("$REMOVE" "$TMP" </dev/null 2>&1); rc=$?
[ "$rc" -ne 0 ]; expect "remove: refuses a path outside a repository" $?

# A landed branch with no docker: the worktree and the branch go, with no output on stdout.
new_origin rm1
W=$(cd "$TMP/rm1" && PATH=$NO_DOCKER "$CREATE" "feature/done-work" 2>/dev/null)
out=$(PATH=$NO_DOCKER "$REMOVE" "$W" </dev/null 2>/dev/null); rc=$?
expect "remove: exits 0 with no docker" "$rc"
[ -z "$out" ]; expect "remove: writes nothing to stdout" $?
[ ! -e "$W" ]; expect "remove: deletes the worktree" $?
! git -C "$TMP/rm1" rev-parse --verify --quiet refs/heads/feature/done-work >/dev/null; expect "remove: deletes a landed branch" $?

# An unlanded branch stays.
W=$(cd "$TMP/rm1" && PATH=$NO_DOCKER "$CREATE" "feature/open-work" 2>/dev/null)
echo wip >"$W/wip"
"${GIT[@]}" -C "$W" add wip
"${GIT[@]}" -C "$W" commit -q -m wip
out=$(PATH=$NO_DOCKER "$REMOVE" "$W" </dev/null 2>&1); rc=$?
expect "remove: exits 0 on an unlanded branch" "$rc"
[ ! -e "$W" ]; expect "remove: still deletes the worktree" $?
git -C "$TMP/rm1" rev-parse --verify --quiet refs/heads/feature/open-work >/dev/null; expect "remove: keeps an unlanded branch" $?
printf '%s' "$out" | grep -q 'kept branch'; expect "remove: says that it kept the branch" $?

# The hook form, and the docker teardown. The fake docker holds containers for the project.
W=$(cd "$TMP/rm1" && PATH=$NO_DOCKER "$CREATE" "feature/with-stack" 2>/dev/null)
: >"$FAKE_LOG"
printf '{"worktree_path":"%s"}' "$W" | PATH=$WITH_DOCKER FAKE_LIVE="with-stack" "$REMOVE" >/dev/null 2>&1; rc=$?
expect "remove: exits 0 with JSON on stdin" "$rc"
[ ! -e "$W" ]; expect "remove: the hook form deletes the worktree" $?
grep -q 'compose -p with-stack down --volumes' "$FAKE_LOG"; expect "remove: tears down the compose project" $?
grep -q '^rm -f cid-with-stack' "$FAKE_LOG"; expect "remove: removes the project's containers by label" $?

# A project with no stack and no containers gets no docker call.
W=$(cd "$TMP/rm1" && PATH=$NO_DOCKER "$CREATE" "feature/no-stack" 2>/dev/null)
: >"$FAKE_LOG"
PATH=$WITH_DOCKER FAKE_LIVE="" "$REMOVE" "$W" >/dev/null 2>&1
[ ! -s "$FAKE_LOG" ]; expect "remove: makes no docker change for a project with no stack" $?

# --- fleet ----------------------------------------------------------------------
new_origin fl
A=$(cd "$TMP/fl" && PATH=$NO_DOCKER "$CREATE" "feature/landed-a" 2>/dev/null)
B=$(cd "$TMP/fl" && PATH=$NO_DOCKER "$CREATE" "feature/dirty-b" 2>/dev/null)
echo scratch >"$B/scratch"
C=$(cd "$TMP/fl" && PATH=$NO_DOCKER "$CREATE" "feature/kept-c" 2>/dev/null)
D=$(cd "$TMP/fl" && PATH=$NO_DOCKER "$CREATE" "feature/open-d" 2>/dev/null)
echo wip >"$D/wip"
"${GIT[@]}" -C "$D" add wip
"${GIT[@]}" -C "$D" commit -q -m wip

# No docker: reap is silent and changes nothing, list still works.
out=$(cd "$TMP/fl" && PATH=$NO_DOCKER WORKTREE_IDLE_DAYS=0 "$FLEET" reap 2>&1); rc=$?
expect "fleet: reap exits 0 with no docker" "$rc"
[ -z "$out" ]; expect "fleet: reap is silent with no docker" $?
[ -d "$A" ]; expect "fleet: reap removes nothing with no docker" $?
out=$(cd "$TMP/fl" && PATH=$NO_DOCKER "$FLEET" list 2>&1); rc=$?
expect "fleet: list exits 0 with no docker" "$rc"
printf '%s' "$out" | grep -q 'landed-a' && printf '%s' "$out" | grep -q 'feature/dirty-b'; expect "fleet: list shows each worktree and its branch" $?

# Docker installed, daemon down: quiet reap is silent, plain reap says so.
out=$(cd "$TMP/fl" && PATH=$WITH_DOCKER FAKE_INFO_RC=1 "$FLEET" reap --quiet 2>&1); rc=$?
expect "fleet: reap --quiet exits 0 with the daemon down" "$rc"
[ -z "$out" ]; expect "fleet: reap --quiet is silent with the daemon down" $?
out=$(cd "$TMP/fl" && PATH=$WITH_DOCKER FAKE_INFO_RC=1 "$FLEET" reap 2>&1)
printf '%s' "$out" | grep -q 'docker is not running'; expect "fleet: reap says that the daemon is down" $?

# Young worktrees are kept: the default is seven idle days.
out=$(cd "$TMP/fl" && PATH=$WITH_DOCKER "$FLEET" reap --quiet 2>&1); rc=$?
expect "fleet: reap --quiet exits 0 on young worktrees" "$rc"
[ -z "$out" ] && [ -d "$A" ]; expect "fleet: reap keeps a worktree that is not idle yet" $?

# Idle now: only the clean landed worktree goes. --keep protects another one.
printf 'ghost\t%s/.claude/worktrees/gone\texited\n' "$TMP/fl" >"$FAKE_PROJECTS"
printf 'sibling\t/elsewhere/.claude/worktrees/x\trunning\n' >>"$FAKE_PROJECTS"
printf 'shared-edge\t%s/.claude/worktrees/gone2\texited\n' "$TMP/fl" >>"$FAKE_PROJECTS"
: >"$FAKE_LOG"
# Plain reap would also remove kept-c. Pass it as --keep.
out=$(cd "$TMP/fl" && PATH=$WITH_DOCKER WORKTREE_IDLE_DAYS=0 FAKE_LIVE="ghost landed-a" "$FLEET" reap --dry-run --keep "$C" 2>&1); rc=$?
expect "fleet: reap --dry-run exits 0" "$rc"
printf '%s' "$out" | grep -q 'would removing landed-a'; expect "fleet: reap --dry-run names the landed worktree" $?
printf '%s' "$out" | grep -q 'would destroying orphan ghost'; expect "fleet: reap --dry-run names the orphan" $?
[ -d "$A" ] && [ ! -s "$FAKE_LOG" ]; expect "fleet: reap --dry-run changes nothing" $?

out=$(cd "$TMP/fl" && PATH=$WITH_DOCKER WORKTREE_IDLE_DAYS=0 FAKE_LIVE="ghost landed-a" "$FLEET" reap --keep "$C" 2>&1); rc=$?
expect "fleet: reap exits 0" "$rc"
[ ! -e "$A" ]; expect "fleet: reap removes a clean landed worktree" $?
! git -C "$TMP/fl" rev-parse --verify --quiet refs/heads/feature/landed-a >/dev/null; expect "fleet: reap deletes the landed branch" $?
[ -d "$B" ]; expect "fleet: reap keeps a worktree with uncommitted changes" $?
[ -d "$C" ]; expect "fleet: reap keeps a --keep path" $?
[ -d "$D" ]; expect "fleet: reap keeps an unlanded worktree" $?
grep -q 'compose -p landed-a down' "$FAKE_LOG"; expect "fleet: reap tears the removed worktree's stack down through remove" $?
grep -q '^rm -f cid-ghost' "$FAKE_LOG"; expect "fleet: reap destroys an orphan stack by label" $?
! grep -q 'sibling' "$FAKE_LOG"; expect "fleet: reap never touches another checkout's stack" $?
! grep -q 'shared-edge' "$FAKE_LOG"; expect "fleet: reap never touches a *-edge project" $?

# The caller's own worktree is never reaped, even with no --keep.
out=$(cd "$D" && PATH=$WITH_DOCKER WORKTREE_IDLE_DAYS=0 "$FLEET" reap 2>&1)
[ -d "$D" ]; expect "fleet: reap keeps the worktree it runs in" $?

# --- reap-stacks.sh finds the fleet script -----------------------------------------
new_origin hook
mkdir -p "$TMP/hook/.claude/hooks"
ln -s "$REPO/bin/worktree-fleet.sh" "$TMP/hook/.claude/hooks/worktree-fleet.sh"
HW=$(cd "$TMP/hook" && PATH=$NO_DOCKER "$CREATE" "feature/hook-w" 2>/dev/null)
out=$(printf '{"cwd":"%s"}' "$TMP/hook" | PATH=$WITH_DOCKER WORKTREE_IDLE_DAYS=0 "$REPO/bin/reap-stacks.sh" 2>&1); rc=$?
expect "reap-stacks: exits 0 with the linked fleet script" "$rc"
[ -z "$out" ]; expect "reap-stacks: stays silent when the fleet script runs" $?
[ ! -e "$HW" ]; expect "reap-stacks: runs the linked bin/worktree-fleet.sh" $?
new_origin hook2
mkdir -p "$TMP/hook2/.claude/hooks"
ln -s "$REPO/bin/worktree-fleet.sh" "$TMP/hook2/.claude/hooks/worktree-fleet.sh"
HW2=$(cd "$TMP/hook2" && PATH=$NO_DOCKER "$CREATE" "feature/hook-keep" 2>/dev/null)
printf '{"cwd":"%s"}' "$HW2" | PATH=$WITH_DOCKER WORKTREE_IDLE_DAYS=0 "$REPO/bin/reap-stacks.sh" >/dev/null 2>&1
[ -d "$HW2" ]; expect "reap-stacks: protects the session's own worktree" $?

# --- No script names a project, a compose file, or a port ---------------------------
# Comment lines may name the source repo. Code lines may not.
# The default port range and the compose file names are generic. Both are configurable or detected.
! cat "$REPO"/bin/worktree-common.sh "$REPO"/bin/worktree-create.sh "$REPO"/bin/worktree-remove.sh "$REPO"/bin/worktree-fleet.sh \
    | grep -v '^[[:space:]]*#' | grep -Eiq 'someones|devspace|composer|tailwind|symfony|traefik|app/|\.env\.local'
expect "no hard-coded project, stack, or port in code lines" $?

# --- The installer wires them into a consuming project -------------------------------
P="$TMP/consumer"
mkdir -p "$P/.claude/agent-standards"
git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$P/.claude/agent-standards" -xf -
"${GIT[@]}" -C "$P/.claude/agent-standards" init -q -b main
"${GIT[@]}" -C "$P/.claude/agent-standards" add -A
"${GIT[@]}" -C "$P/.claude/agent-standards" commit -q -m "Copy the standards"
bash "$P/.claude/agent-standards/bin/install.sh" "$P" >/dev/null; rc=$?
expect "install: exits 0" "$rc"
for s in create remove fleet common; do
    h=worktree-$s.sh
    [ -L "$P/.claude/hooks/$h" ] && [ -x "$P/.claude/hooks/$h" ]; expect "install: links and can run $h" $?
    [ "$(readlink "$P/.claude/hooks/$h")" = "../agent-standards/bin/$h" ]; expect "install: $h points into the submodule" $?
    ! jq -e --arg h "$h" '[.hooks[][].hooks[].command] | any(endswith($h))' "$P/.claude/settings.json" >/dev/null; expect "install: no hook runs $h" $?
done
bash "$P/.claude/agent-standards/bin/install.sh" --check "$P" >/dev/null; expect "install: --check passes after install" $?
rm "$P/.claude/hooks/worktree-fleet.sh"
out=$(bash "$P/.claude/agent-standards/bin/install.sh" --check "$P"); rc=$?
[ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'worktree-fleet.sh is missing'; expect "install: --check names a missing worktree link" $?
bash "$P/.claude/agent-standards/bin/install.sh" "$P" >/dev/null

# A linked script finds its helpers, and the fleet runs from the consuming project.
mkdir -p "$P/.git-init" && rm -rf "$P/.git-init"
"${GIT[@]}" -C "$P" init -q -b main 2>/dev/null
out=$(cd "$P" && PATH=$NO_DOCKER "$P/.claude/hooks/worktree-fleet.sh" reap </dev/null 2>&1); rc=$?
expect "install: the linked fleet script runs and exits 0" "$rc"
[ -z "$out" ]; expect "install: the linked fleet script is silent with no docker" $?

# The project state helper has its own test. Run it here so the one CI step covers both.
"$REPO/bin/project-state.test.sh"; expect "project-state: its own test passes" $?
"$REPO/hooks/run-late-checklists.test.sh"; expect "run-late-checklists: its own test passes" $?
"$REPO/bin/hourly-qc.test.sh"; expect "hourly-qc: its own test passes" $?

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
