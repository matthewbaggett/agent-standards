# shellcheck shell=bash
#
# Vendored reference implementation (PHP/Symfony + Docker Compose). Copy this whole
# tools/worktree-fleet/ directory into your project as scripts/worktree/ and scripts/session/,
# then adapt it. See docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist — state
# dir name, app/vendor/composer/tailwind assumptions, the shared edge/Traefik step, the port
# range, the secrets list. This is not a drop-in like tools/vale/: the stack-specific parts need
# real edits, not just a symlink.
#
# Shared helpers for the WorktreeCreate / WorktreeRemove / SessionStart /
# SessionEnd hooks and the `make stacks` / `make reap` fleet commands.
# Sourced, not run.
#
# Hook stdout is a protocol channel — WorktreeCreate may emit *only* the worktree
# path there, and anything else makes Claude hang parsing it. So every script here
# talks to the user on fd 3, which points at the terminal when there is one and at
# stderr otherwise (`claude -p`, CI).

# `[ -w /dev/tty ]` is true even with no controlling terminal, so open it for real
# in a subshell first — otherwise the exec itself errors on every headless run.
if ( : >/dev/tty ) 2>/dev/null; then
    exec 3>/dev/tty
else
    exec 3>&2
fi

log() { printf '%s\n' "$*" >&3; }
die() { log "worktree hook: $*"; exit 1; }

# Dev-stack ports live just above the default 7500 so a stray listener is
# recognisably ours.
WORKTREE_PORT_MIN=7510
WORKTREE_PORT_MAX=7899

# Lowercase, collapse anything non-alphanumeric to single dashes, trim the ends.
slugify() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-\{1,\}//' -e 's/-\{1,\}$//'
}

# The main checkout, resolved from any path inside the repo — including from
# within a worktree, where --git-common-dir points back at the primary .git.
repo_root() {
    dirname "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)"
}

port_in_use() {
    lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
}

# How long a landed worktree has to sit untouched before the reaper takes it.
# Overridable from the environment for a one-off sweep: WORKTREE_IDLE_DAYS=0 make reap.
WORKTREE_IDLE_DAYS=${WORKTREE_IDLE_DAYS:-7}

# ── running setup steps in parallel ──────────────────────────────────────────
#
# The create and remove hooks each end in a few slow, independent steps — for
# create: submodule init, the composer chain, the docker edge; for remove: the
# docker teardown alongside the git-side `landed_base` and port sweep. They touch
# disjoint resources and none reads another's output, so running them
# concurrently while the foreground does the cheap ordered work turns a sum of
# durations into the slowest single branch.
#
# Each branch buffers its own fd-3 output into a file so parallel branches don't
# interleave their lines; the join flushes them one branch at a time. A branch's
# exit status goes to a status file and is read back with `branch_status` — a
# backgrounded subshell can't abort the parent by its own exit, so a fatal step
# (a failed `composer install`) is caught at the join instead.
#
# `bg_start` must run before any `run_branch`; the caller owns cleanup — fold
# `rm -rf "$WORKTREE_BG_DIR"` into its existing EXIT trap.
WORKTREE_BG_DIR=""
bg_start() { WORKTREE_BG_DIR=$(mktemp -d); }

# run_branch <name> <fn>: run <fn> in the background with fd 3 redirected to its
# own buffer, recording its exit status. <fn> is an ordinary function defined by
# the caller and may use log/step freely.
run_branch() {
    local name=$1 fn=$2
    (
        exec 3>"$WORKTREE_BG_DIR/$name.log"
        if "$fn"; then printf 0 > "$WORKTREE_BG_DIR/$name.status"
        else printf '%s' "$?" > "$WORKTREE_BG_DIR/$name.status"; fi
    ) &
    eval "WORKTREE_BG_PID_$name=\$!"
}

# join_branch <name>: wait for the branch, then flush its buffered output so the
# lines stay grouped under the branch that produced them.
join_branch() {
    local name=$1 pid="WORKTREE_BG_PID_$1"
    wait "${!pid}" 2>/dev/null || true
    cat "$WORKTREE_BG_DIR/$name.log" >&3 2>/dev/null || true
}

# branch_status <name>: the branch's exit status, or 1 if it never wrote one.
branch_status() { cat "$WORKTREE_BG_DIR/$1.status" 2>/dev/null || printf 1; }

# ── keeping local refs level with origin ─────────────────────────────────────
#
# Shared by WorktreeCreate, which needs a fresh base to cut a branch from, and
# SessionStart, which needs local main not to have drifted while nobody was
# looking. Both take the main checkout as their first argument.

# Start from the newest refs we can reach, without making the network a hard
# dependency: best-effort (GIT_TERMINAL_PROMPT=0 so a missing credential fails
# fast instead of hanging on a prompt), and every caller degrades to whatever is
# already local when it fails. The whole remote is fetched, not just main,
# because a resumed branch may have moved on origin too.
fetch_origin() {
    GIT_TERMINAL_PROMPT=0 git -C "$1" fetch --prune origin >&3 2>&1 \
        || log "    ! fetch failed — working from the refs already local"
}

# The worktree that has <branch> checked out, if any — the main checkout counts.
checkout_dir() {
    git -C "$1" worktree list --porcelain \
        | awk -v b="branch refs/heads/$2" '/^worktree /{wt=substr($0,10)} $0==b{print wt; exit}'
}

# Bring refs/heads/<branch> up to origin/<branch>, but only ever as a
# fast-forward: a local branch holding commits origin doesn't have is left
# exactly as it is. A branch nobody has checked out moves by ref update alone; a
# checked-out one is moved through its own worktree so index and working tree
# stay consistent, and is skipped outright if that worktree is dirty.
fast_forward() {
    local root=$1 branch=$2 remote="origin/$2" wt
    git -C "$root" rev-parse --verify --quiet "refs/remotes/$remote" >/dev/null || return 0
    git -C "$root" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null || return 0
    [ "$(git -C "$root" rev-parse "$branch")" != "$(git -C "$root" rev-parse "$remote")" ] || return 0

    if ! git -C "$root" merge-base --is-ancestor "$branch" "$remote"; then
        log "    ! $branch has commits $remote doesn't — left where it is"
        return 0
    fi

    wt=$(checkout_dir "$root" "$branch")
    if [ -n "$wt" ]; then
        if [ -n "$(git -C "$wt" status --porcelain)" ]; then
            log "    ! $branch is checked out with local changes in $wt — left where it is"
            return 0
        fi
        git -C "$wt" merge --ff-only "$remote" >&3 2>&1 \
            || { log "    ! could not fast-forward $branch in $wt"; return 0; }
    else
        git -C "$root" update-ref "refs/heads/$branch" "$remote" \
            || { log "    ! could not fast-forward $branch"; return 0; }
    fi
    log "    $branch → $(git -C "$root" rev-parse --short "$branch") (was behind $remote)"
}

# ── the app's vendor/ and var/, in the main checkout ─────────────────────────
#
# Two things need the *main* checkout to have these, and neither says so when it
# doesn't:
#
#   * `branch_vendor` (create.sh) seeds a new worktree by reflink-copying
#     $ROOT/app/vendor when the lockfiles agree. With no vendor/ to copy, that
#     test silently fails open and every worktree creation falls back to a cold
#     install — minutes each, on every branch, for as long as it stays missing.
#   * Anything run from the main checkout — a lint, `bin/console`, phpstan —
#     needs the autoloader, which lives there and nowhere else.
#
# app/var/ is only a mkdir. Symfony creates it on first boot, but it is also
# where this function keeps its lock and its log, so it has to exist first.

# A worktree whose WorktreeCreate run never reached (or never finished) the
# submodule step is otherwise silent about it forever: `.claude/agent-standards`
# just sits there as an empty directory, so CLAUDE.md's `@import` quietly reads
# as nothing and the symlinked skills/commands (triage-loop, audit-docs,
# ci-local, vcs-check) point at files that don't exist. Nothing else ever
# re-checks a worktree's own submodules after creation — repo_root() sends
# every other caller here to the *main* checkout instead. `git submodule
# status` is a local, network-free read, so this costs nothing on the common
# path where everything is already initialised.
ensure_submodules() {
    local root=$1
    git -C "$root" submodule status --recursive 2>/dev/null | grep -q '^-' || return 0
    log "    some submodules are uninitialised — running \`git submodule update --init\`"
    git -C "$root" submodule update --init --recursive --jobs 8 >&3 2>&1 \
        || log "    ! submodule init failed — CLAUDE.md's agent-standards import will be empty"
}

# vendor/ is present *and* reflects the current lockfile. composer rewrites
# installed.php on every install, so it postdates composer.lock exactly when the
# two agree; testing for autoload.php alone would call a tree that is one
# lockfile bump stale "current".
app_deps_current() {
    [ -f "$1/app/vendor/autoload.php" ] || return 1
    [ -f "$1/app/composer.lock" ] || return 0
    [ "$1/app/vendor/composer/installed.php" -nt "$1/app/composer.lock" ]
}

ensure_app_deps() {
    local root=$1 lock log_file
    [ -f "$root/app/composer.json" ] || return 0

    mkdir -p "$root/app/var" 2>/dev/null || return 0
    app_deps_current "$root" && return 0

    lock="$root/app/var/session-vendor-install.lock"
    log_file="$root/app/var/session-vendor-install.log"

    log "    app/vendor is missing or older than composer.lock — installing in the background"
    log "    (progress: app/var/session-vendor-install.log; or run \`make install\` yourself)"

    # A cold install is minutes and this hook's budget is 60s
    # (.claude/settings.json). Composer killed at the timeout leaves a vendor/
    # complete enough to look installed and isn't — the same trap create.sh
    # documents for a died post-install script, and the one app_deps_current
    # above would then read as current. So the work is detached instead of run
    # inline: the hook returns at once and the install outlives the session
    # start. setsid gives it its own process group, so whatever reaps the hook
    # can't take the install with it.
    #
    # `flock -n` matters more than it looks. repo_root() resolves to this same
    # checkout from *every* session, worktree sessions included, so without it
    # opening several at once would start several composers in one directory.
    # The losers exit immediately rather than queueing behind the winner.
    #
    # 512M has to reach composer's grandchildren rather than composer alone: the
    # install ends in Flex's @auto-scripts → `bin/console cache:clear`, which
    # needs more than PHP's stock 128M to warm the Twig cache. PHP_INI_SCAN_DIR
    # is inherited by the whole process tree where `php -d` stops at the process
    # it is passed to; the leading colon keeps the compiled-in scan dir loaded so
    # the host's own extension ini files still apply. create.sh carries the long
    # version of both points.
    #
    # cd into app/ — never `--working-dir`. The auto-scripts resolve public/ and
    # assets/ from the working directory, so running this a level up scatters a
    # vendor/, public/ and assets/ across the repo root that no .gitignore rule
    # matches, because they are all anchored to /app/.
    # shellcheck disable=SC2016 # single-quoted on purpose: $1/$2 are the inner
    # sh -c's own positional params (bound below via `_ "$root" "$lock"`), not
    # meant to expand in this outer shell.
    setsid nohup sh -c '
        root=$1 lock=$2
        ini=$(mktemp -d) || exit 0
        printf "memory_limit = 512M\n" > "$ini/zz-session.ini"
        export PHP_INI_SCAN_DIR=":$ini"
        cd "$root/app" || { rm -rf "$ini"; exit 0; }
        flock -n "$lock" composer install --no-interaction --no-progress
        status=$?
        rm -rf "$ini"
        exit $status
    ' _ "$root" "$lock" >"$log_file" 2>&1 </dev/null &
}

# The base <branch> has already landed in, printed on stdout; non-zero when it
# has landed in neither. `git branch -d` measures "merged" against the main
# checkout's HEAD — whatever branch happens to be checked out there — so ask
# about main directly instead.
#
# Both mains count: create.sh branches off origin/main when it can reach it, so a
# worktree with no commits of its own sits on origin/main and is not an ancestor
# of a stale local main.
#
# Ancestry alone is not enough to answer this. PRs here are squash-merged, so a
# branch that has fully landed keeps commits that are ancestors of nothing, and
# an ancestry test calls every branch in this repo unlanded — which would leave
# the reaper unable to collect anything it was written to collect. So ask the
# question the caller is actually asking — "is there anything here to lose?" —
# by merging the branch back and seeing whether it changes anything: a branch
# whose work is already in $base, however it got there, merges to $base's own
# tree. That covers squashes, rebases and cherry-picks alike.
#
# It stays biased toward keeping. A conflict, or a git too old for
# `--write-tree` (< 2.38), fails the merge and reads as unlanded, and $base
# moving on top of the same lines the branch touched conflicts rather than
# matching — wrong in the direction that only costs disk.
landed_base() {
    local root=$1 branch=$2 base tree
    [ -n "$branch" ] && [ "$branch" != HEAD ] || return 1
    for base in origin/main main; do
        git -C "$root" rev-parse --verify --quiet "$base" >/dev/null || continue
        if git -C "$root" merge-base --is-ancestor "$branch" "$base" 2>/dev/null; then
            printf '%s' "$base"
            return 0
        fi
        tree=$(git -C "$root" merge-tree --write-tree "$base" "$branch" 2>/dev/null) || continue
        if [ "$tree" = "$(git -C "$root" rev-parse "$base^{tree}" 2>/dev/null)" ]; then
            printf '%s' "$base"
            return 0
        fi
    done
    return 1
}

# Ports already handed out to sibling worktrees, whether or not they are running.
# A stopped worktree still owns its ports, so probing listeners alone isn't
# enough. Every `*_PORT` in the env block counts, not just APP_PORT: a worktree
# created before the hub was embedded still carries a MERCURE_PORT claim, and
# any future per-service port should be honoured without touching this.
claimed_ports() {
    local settings
    for settings in "$1"/.claude/worktrees/*/.claude/settings.local.json; do
        [ -f "$settings" ] || continue
        jq -r '(.env // {}) | to_entries[]
               | select(.key | endswith("_PORT"))
               | select(.value != null and .value != "") | .value' \
            "$settings" 2>/dev/null
    done
}

# Deterministic port for one service of a worktree: the same branch always
# starts at the same offset, so a re-created worktree lands back on its old
# ports. Linear-probes forward when that port is already claimed by a sibling
# worktree, held by an unrelated listener, or listed in $4 — a space-separated
# list of ports handed out earlier in this same run, which aren't in any
# settings file yet.
#
# `app` hashes the bare branch name, as it always has, so worktrees created
# before this took more than one port keep the port they were given; every other
# service salts the hash with its own name so it lands elsewhere in the range.
worktree_port() {
    local branch=$1 root=$2 service=${3:-app} extra=${4:-}
    local seed span offset port i taken
    span=$(( WORKTREE_PORT_MAX - WORKTREE_PORT_MIN + 1 ))
    seed=$branch
    [ "$service" = app ] || seed="$service:$branch"
    offset=$(( 0x$(printf '%s' "$seed" | shasum -a 256 | cut -c1-8) % span ))
    taken=" $(claimed_ports "$root" | tr '\n' ' ') $extra "

    for (( i = 0; i < span; i++ )); do
        port=$(( WORKTREE_PORT_MIN + (offset + i) % span ))
        case $taken in
            *" $port "*) continue ;;
        esac
        port_in_use "$port" || { printf '%s' "$port"; return 0; }
    done

    # Every port in the range is spoken for — hand back the deterministic one and
    # let compose report the collision rather than failing the whole hook.
    printf '%s' "$(( WORKTREE_PORT_MIN + offset ))"
}

# ── the worktree stack fleet ─────────────────────────────────────────────────
#
# Each worktree runs its own compose project, and the durable record of that is
# on the containers, not in the repository: compose stamps every container it
# creates with `com.docker.compose.project` and
# `com.docker.compose.project.working_dir`. Reading those back is the only thing
# that makes an *orphan* — a stack whose worktree has since been deleted —
# findable at all, because everything else went with the worktree. The project
# name and port live in its own `.claude/settings.local.json`, and the name is
# not reliably derivable from the directory either: an e2e run on this machine
# left a project called `e2e-local-mercure137` sitting in a worktree directory
# named `mercure-pr137-conflicts-637f38`.

# The machine-wide edge Traefik is not a worktree stack, even though its
# containers claim to have been started from one — it is started by whichever
# worktree first needs it (docs/edge.md) and adopted by every one after, so its
# working_dir points at some long-deleted directory. That is exactly the shape of
# an orphan, and every other stack on the machine routes through it, so exclude
# it by name along with anything else following the `<thing>-edge` convention.
is_edge_project() {
    case $1 in
        someones-edge|*-edge) return 0 ;;
        *) return 1 ;;
    esac
}

# Last-modified time of a path in epoch seconds, empty if it doesn't exist. The
# two `stat` implementations agree on nothing else: GNU coreutils reads an mtime
# as `-c %Y`, BSD/macOS as `-f %m`.
#
# **Do not chain the two with `||`.** That is what this did, and it is broken on
# Linux, because `-f` is a valid GNU flag that means something else entirely —
# "print file *system* status". So `stat -f %m <path>` there prints a multi-line
# block-size report on *stdout*, exits non-zero, and the fallback appends the
# real epoch to the bottom of it. The caller then gets a paragraph where it
# expected an integer, which is what made `make stacks` die on Linux with
# `[: File: "/home/.../gitdir": integer expected`.
#
# Probe the dialect once instead, and call only the one this host speaks. The
# probe runs against `.`, which always exists, so its answer is about the
# implementation rather than about the path being asked for.
#
# main independently carried a narrower fix for the same bug while this branch
# was open: swap the `||` order so GNU's `-c %Y` is tried first, since BSD stat
# rejects `-c` outright rather than misinterpreting it. That also works — but it
# depends on every BSD stat continuing to fail `-c` cleanly, an assumption this
# probe doesn't need to make. Superseded here rather than kept alongside it.
_mtime_dialect=
mtime_of() {
    if [ -z "$_mtime_dialect" ]; then
        if stat -c %Y . >/dev/null 2>&1; then _mtime_dialect=gnu; else _mtime_dialect=bsd; fi
    fi
    if [ "$_mtime_dialect" = gnu ]; then
        stat -c %Y "$1" 2>/dev/null || true
    else
        stat -f %m "$1" 2>/dev/null || true
    fi
}

# A worktree's private git directory — `$WT/.git` is a file pointing at
# `$ROOT/.git/worktrees/<name>`, not a directory of its own.
worktree_gitdir() {
    [ -e "$1/.git" ] || return 1
    if [ -f "$1/.git" ]; then
        sed -n 's/^gitdir: //p' "$1/.git"
    else
        printf '%s' "$1/.git"
    fi
}

# Whole days since anything last happened in a worktree, or empty if that can't
# be established.
#
# Measured on the private git directory rather than the working tree: every git
# command rewrites something in there (index, HEAD, logs), so it tracks somebody
# *working*, while the working tree's own mtime moves for a build, a compose bind
# mount or a `find` with nobody at the keyboard. It is deliberately blind to
# whether containers are running — a stack left up by a session that died two
# weeks ago is not evidence that anyone is there.
worktree_idle_days() {
    local wt=$1 gd newest m f
    gd=$(worktree_gitdir "$wt") || return 1
    [ -d "$gd" ] || return 1
    newest=$(mtime_of "$gd")
    for f in "$gd"/*; do
        [ -f "$f" ] || continue
        m=$(mtime_of "$f")
        if [ -n "$m" ] && [ "$m" -gt "${newest:-0}" ]; then newest=$m; fi
    done
    [ -n "$newest" ] || return 1
    printf '%s' "$(( ( $(date +%s) - newest ) / 86400 ))"
}

# Whole days since the newest container in a compose project was last started —
# the only activity signal left for an orphan, which has no git directory.
project_idle_days() {
    local newest
    newest=$(docker ps -a --filter "label=com.docker.compose.project=$1" \
        --format '{{.CreatedAt}}' 2>/dev/null | sort | tail -1)
    [ -n "$newest" ] || return 1
    # `docker ps` prints a local-time "2026-08-04 14:04:25 +0100 BST"; both dates
    # can parse that back given the format, and neither uses the other's flag.
    local epoch
    epoch=$(date -j -f '%Y-%m-%d %H:%M:%S %z' "${newest% *}" +%s 2>/dev/null \
        || date -d "${newest% *}" +%s 2>/dev/null) || return 1
    printf '%s' "$(( ( $(date +%s) - epoch ) / 86400 ))"
}

# The host port a project publishes for the app container, read off the running
# containers rather than out of the worktree — an orphan has no settings file
# left, and that is the case where the answer matters most, since the port is
# still being held against the range create.sh hands out of.
project_app_port() {
    docker ps -a --filter "label=com.docker.compose.project=$1" --format '{{.Ports}}' 2>/dev/null \
        | sed -n 's/.*0\.0\.0\.0:\([0-9]\{1,5\}\)->80\/tcp.*/\1/p' | head -1
}

# One line per compose project started from a worktree directory, tab-separated:
#
#   <project>	<working_dir>	<running containers>	<total containers>
#
# Includes projects whose working_dir no longer exists — that is the whole point
# — and projects belonging to another checkout on this machine, which the callers
# list but never touch.
docker_worktree_projects() {
    docker ps -a --filter 'label=com.docker.compose.project' \
        --format '{{.Label "com.docker.compose.project"}}	{{.Label "com.docker.compose.project.working_dir"}}	{{.State}}' \
        2>/dev/null \
    | awk -F'\t' '
        $1 != "" && $2 ~ /\/\.claude\/worktrees\// {
            key = $1 FS $2
            total[key]++
            if ($3 == "running" || $3 == "restarting") running[key]++
        }
        END {
            for (k in total) {
                split(k, p, FS)
                print p[1] FS p[2] FS (running[k] + 0) FS total[k]
            }
        }' \
    | sort
}

# The compose project a worktree directory uses: what create.sh recorded, falling
# back to the same slug create.sh would have derived.
worktree_project() {
    local project
    project=$(jq -r '.env.COMPOSE_PROJECT_NAME // empty' \
        "$1/.claude/settings.local.json" 2>/dev/null || true)
    [ -n "$project" ] || project=$(slugify "$(basename "$1")")
    printf '%s' "$project"
}

# Stop every container in a project, by label rather than through `docker compose
# stop`, which wants a compose file an orphan no longer has.
stop_project() {
    local ids
    ids=$(docker ps -q --filter "label=com.docker.compose.project=$1" 2>/dev/null || true)
    [ -n "$ids" ] || return 0
    # shellcheck disable=SC2086  # deliberate word-splitting of an id list
    docker stop -t 10 $ids >&3 2>&1 || true
}

# Remove every network still labelled for a project, retrying while the last
# containers let go of it.
#
# `docker compose down` removes its networks as the final step, by which point
# the containers it has just signalled may still be detaching — and it reports
# the loss as a *warning* ("Network <project>_platform  Resource is still in
# use") while exiting 0, so nothing upstream ever notices. `_default` usually
# survives the race and `_platform` usually doesn't, which is how five
# zero-container `*_platform` networks accumulated on this machine from
# worktrees that no longer exist. That matters beyond untidiness: each one holds
# a subnet out of Docker's default address pool, and once the pool is exhausted
# no new worktree stack can start at all.
#
# Non-fatal in the style of the rest of the teardown — a network that is
# genuinely still in use is reported and left alone rather than failing the hook.
WORKTREE_NETWORK_RM_TRIES=${WORKTREE_NETWORK_RM_TRIES:-5}

project_networks() {
    docker network ls -q --filter "label=com.docker.compose.project=$1" 2>/dev/null || true
}

remove_project_networks() {
    local project=$1 attempt nets names
    for (( attempt = 1; attempt <= WORKTREE_NETWORK_RM_TRIES; attempt++ )); do
        nets=$(project_networks "$project")
        [ -n "$nets" ] || return 0
        # Errors are expected on the early attempts and are the reason we retry,
        # so they are swallowed here and summarised once at the end instead.
        # shellcheck disable=SC2086  # deliberate word-splitting of an id list
        docker network rm $nets >/dev/null 2>&1 || true
        nets=$(project_networks "$project")
        [ -n "$nets" ] || return 0
        [ "$attempt" -lt "$WORKTREE_NETWORK_RM_TRIES" ] || break
        sleep "$attempt"
    done

    names=$(docker network ls --filter "label=com.docker.compose.project=$project" \
        --format '{{.Name}}' 2>/dev/null | tr '\n' ' ')
    log "    ! network(s) still in use after $WORKTREE_NETWORK_RM_TRIES attempts: ${names% }"
    log "      remove by hand once idle:  docker network rm ${names% }"
}

# Destroy a project completely: containers, networks, volumes, built images.
#
# `docker compose down` first when the directory it was started from is still
# there, because it is the tidiest about networks — then a sweep by label,
# because an orphan has no compose file left to read and an older stack declares
# volumes today's compose.yaml has never heard of (one found on this machine
# still had a `db-data` from before the service was renamed). `--rmi local`
# drops the image compose built for `app`; an orphan with no directory left has
# no compose file to run that against, so the image sweep by label below is
# what catches it there instead.
#
# The network sweep retries: `docker rm -f` returns as soon as the daemon has
# killed the containers, which is not the same moment they have finished
# detaching from the network (see remove_project_networks).
nuke_project() {
    local project=$1 dir=${2:-} ids
    if [ -n "$dir" ] && [ -d "$dir" ]; then
        ( cd "$dir" && docker compose -p "$project" down --volumes --remove-orphans --rmi local ) >&3 2>&1 || true
    fi
    ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086  # deliberate word-splitting of an id list
    [ -z "$ids" ] || docker rm -f $ids >&3 2>&1 || true
    remove_project_networks "$project"
    ids=$(docker volume ls -q --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086
    [ -z "$ids" ] || docker volume rm $ids >&3 2>&1 || true
    ids=$(docker images -q --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086
    [ -z "$ids" ] || docker rmi $ids >&3 2>&1 || true
}
