# shellcheck shell=bash
#
# Shared helpers for bin/worktree-create.sh, bin/worktree-remove.sh, and bin/worktree-fleet.sh.
# Sourced, not run.
#
# Ported from the Someones.Computer worktree scripts. Nothing here names a project, a compose
# file, or a port. A project with no docker stack gets git work only.
#
# The helpers talk to the person on stderr. Stdout stays free for the one thing a caller may
# parse: worktree-create.sh prints the new worktree path there and nothing else.
#
# env:  WORKTREE_IDLE_DAYS   days a landed worktree sits untouched before the reaper takes it.
#                            Default: 7.
#       WORKTREE_PORT_MIN    first port that create may hand out. Default: 7510.
#       WORKTREE_PORT_MAX    last port that create may hand out. Default: 7899.
#       WORKTREE_PORT_VAR    name of the env variable that holds the port. Default: APP_PORT.
#       WORKTREE_EDGE_PROJECTS  compose projects that are shared infrastructure, not worktree
#                            stacks, separated by spaces. A project named *-edge also counts.
#       SESSION_DEFAULT_BRANCH  the default branch. Default: what origin/HEAD names, else main.

log() { printf '%s\n' "$*" >&2; }
die() { log "worktree: $*"; exit 1; }

WORKTREE_IDLE_DAYS=${WORKTREE_IDLE_DAYS:-7}
WORKTREE_PORT_MIN=${WORKTREE_PORT_MIN:-7510}
WORKTREE_PORT_MAX=${WORKTREE_PORT_MAX:-7899}
WORKTREE_PORT_VAR=${WORKTREE_PORT_VAR:-APP_PORT}
WORKTREE_NETWORK_RM_TRIES=${WORKTREE_NETWORK_RM_TRIES:-5}

# Lowercase, collapse anything non-alphanumeric to single dashes, trim the ends.
slugify() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-\{1,\}//' -e 's/-\{1,\}$//'
}

# The main checkout, resolved from any path inside the repo. From inside a worktree,
# --git-common-dir points back at the primary .git.
repo_root() {
    local common
    common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
    dirname "$common"
}

# The default branch: $SESSION_DEFAULT_BRANCH, else what origin/HEAD names, else main.
default_branch() {
    local b=${SESSION_DEFAULT_BRANCH:-}
    if [ -z "$b" ]; then
        b=$(git -C "$1" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
        b=${b#origin/}
    fi
    printf '%s' "${b:-main}"
}

# True when the directory holds a docker compose file. A project without one has no stack.
has_compose_stack() {
    local f
    for f in "$1"/compose.yaml "$1"/compose.yml "$1"/compose.*.yaml "$1"/compose.*.yml \
        "$1"/docker-compose.yaml "$1"/docker-compose.yml; do
        [ -f "$f" ] && return 0
    done
    return 1
}

docker_up() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }

port_in_use() {
    command -v lsof >/dev/null 2>&1 || return 1
    lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
}

# --- Keeping local refs level with origin -----------------------------------

# Fetch without making the network a hard dependency. GIT_TERMINAL_PROMPT=0 makes a missing
# credential fail fast. Every caller degrades to the refs that already exist.
fetch_origin() {
    git -C "$1" remote get-url origin >/dev/null 2>&1 || return 0
    GIT_TERMINAL_PROMPT=0 git -C "$1" fetch --prune origin >/dev/null 2>&1 \
        || log "    ! fetch failed. Working from the refs already local."
}

# The worktree that has <branch> checked out, if any. The main checkout counts.
checkout_dir() {
    git -C "$1" worktree list --porcelain \
        | awk -v b="branch refs/heads/$2" '/^worktree /{wt=substr($0,10)} $0==b{print wt; exit}'
}

# Bring refs/heads/<branch> level with origin/<branch>, as a fast-forward only. A local branch
# with commits that origin lacks stays as it is. A checked-out branch with local changes stays
# as it is.
fast_forward() {
    local root=$1 branch=$2 remote="origin/$2" wt
    git -C "$root" rev-parse --verify --quiet "refs/remotes/$remote" >/dev/null || return 0
    git -C "$root" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null || return 0
    [ "$(git -C "$root" rev-parse "$branch")" != "$(git -C "$root" rev-parse "$remote")" ] || return 0

    if ! git -C "$root" merge-base --is-ancestor "$branch" "$remote"; then
        log "    ! $branch has commits that $remote lacks. Left where it is."
        return 0
    fi

    wt=$(checkout_dir "$root" "$branch")
    if [ -n "$wt" ]; then
        if [ -n "$(git -C "$wt" status --porcelain --ignore-submodules=all 2>/dev/null)" ]; then
            log "    ! $branch is checked out with local changes in $wt. Left where it is."
            return 0
        fi
        git -C "$wt" merge --ff-only "$remote" >/dev/null 2>&1 \
            || { log "    ! could not fast-forward $branch in $wt"; return 0; }
    else
        git -C "$root" update-ref "refs/heads/$branch" "$remote" \
            || { log "    ! could not fast-forward $branch"; return 0; }
    fi
    log "    $branch is now $(git -C "$root" rev-parse --short "$branch"), level with $remote"
}

# --- Landed branches ----------------------------------------------------------

# The base that <branch> has already landed in, printed on stdout. Non-zero when it has landed
# in neither the remote default branch nor the local one.
#
# Ancestry alone is not enough. A squash merge leaves commits that are ancestors of nothing. So
# merge the branch into the base and compare trees. A branch whose work is already in the base
# merges to the base's own tree, however it got there.
#
# It stays biased toward keeping. A conflict, or a git older than 2.38 that lacks
# `merge-tree --write-tree`, reads as unlanded. That mistake only costs disk.
landed_base() {
    local root=$1 branch=$2 def base tree
    [ -n "$branch" ] && [ "$branch" != HEAD ] || return 1
    def=$(default_branch "$root")
    for base in "origin/$def" "$def"; do
        git -C "$root" rev-parse --verify --quiet "$base" >/dev/null || continue
        [ "$branch" != "$base" ] && [ "$branch" != "$def" ] || continue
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

# --- Ports ---------------------------------------------------------------------

# Ports that sibling worktrees already own, running or not. Every *_PORT in the env block of a
# worktree's .claude/settings.local.json counts.
claimed_ports() {
    local settings
    command -v jq >/dev/null 2>&1 || return 0
    for settings in "$1"/.claude/worktrees/*/.claude/settings.local.json; do
        [ -f "$settings" ] || continue
        jq -r '(.env // {}) | to_entries[]
               | select(.key | endswith("_PORT"))
               | select(.value != null and .value != "") | .value' \
            "$settings" 2>/dev/null
    done
}

# A deterministic port for one service of a worktree. The same branch starts at the same offset,
# so a re-created worktree lands on its old port. The search probes forward past a port that a
# sibling claims, that a listener holds, or that $4 lists. $4 is a space-separated list of ports
# handed out earlier in the same run.
worktree_port() {
    local branch=$1 root=$2 service=${3:-app} extra=${4:-}
    local seed span offset port i taken hash
    span=$(( WORKTREE_PORT_MAX - WORKTREE_PORT_MIN + 1 ))
    seed=$branch
    [ "$service" = app ] || seed="$service:$branch"
    if command -v shasum >/dev/null 2>&1; then
        hash=$(printf '%s' "$seed" | shasum -a 256 | cut -c1-8)
    else
        hash=$(printf '%s' "$seed" | sha256sum | cut -c1-8)
    fi
    offset=$(( 0x$hash % span ))
    taken=" $(claimed_ports "$root" | tr '\n' ' ') $extra "

    for (( i = 0; i < span; i++ )); do
        port=$(( WORKTREE_PORT_MIN + (offset + i) % span ))
        case $taken in
            *" $port "*) continue ;;
        esac
        port_in_use "$port" || { printf '%s' "$port"; return 0; }
    done

    # Every port is spoken for. Hand back the deterministic one and let compose report the clash.
    printf '%s' "$(( WORKTREE_PORT_MIN + offset ))"
}

# --- The worktree stack fleet --------------------------------------------------
#
# Each worktree can run its own compose project. The durable record of that is on the
# containers: compose stamps each one with `com.docker.compose.project` and
# `com.docker.compose.project.working_dir`. Reading those back is the only way to find an
# orphan, which is a stack whose worktree no longer exists.

# Shared infrastructure is not a worktree stack, even if its containers claim a worktree
# directory. Name it in $WORKTREE_EDGE_PROJECTS, or end its project name with -edge.
is_edge_project() {
    local p
    case $1 in *-edge) return 0 ;; esac
    for p in ${WORKTREE_EDGE_PROJECTS:-}; do
        [ "$p" = "$1" ] && return 0
    done
    return 1
}

# Last-modified time of a path in epoch seconds, empty if it does not exist. GNU stat reads it
# as `-c %Y`. BSD stat reads it as `-f %m`. On GNU, `-f` means something else, so probe the
# dialect once and never chain the two with `||`.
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

# A worktree's private git directory. `$WT/.git` is a file that points at
# `$ROOT/.git/worktrees/<name>`.
worktree_gitdir() {
    [ -e "$1/.git" ] || return 1
    if [ -f "$1/.git" ]; then
        sed -n 's/^gitdir: //p' "$1/.git"
    else
        printf '%s' "$1/.git"
    fi
}

# Whole days since anything last happened in a worktree. Empty when that cannot be known.
# Every git command rewrites something in the private git directory, so its mtime tracks a
# person working. The working tree's own mtime also moves for a build with nobody at the keyboard.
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

# Whole days since the newest container of a compose project was created. It is the only
# activity signal left for an orphan, which has no git directory.
project_idle_days() {
    local newest epoch
    newest=$(docker ps -a --filter "label=com.docker.compose.project=$1" \
        --format '{{.CreatedAt}}' 2>/dev/null | sort | tail -1)
    [ -n "$newest" ] || return 1
    # `docker ps` prints a local time such as "2026-08-04 14:04:25 +0100 BST".
    epoch=$(date -j -f '%Y-%m-%d %H:%M:%S %z' "${newest% *}" +%s 2>/dev/null \
        || date -d "${newest% *}" +%s 2>/dev/null) || return 1
    printf '%s' "$(( ( $(date +%s) - epoch ) / 86400 ))"
}

# The first host port that a project publishes, read off its containers. An orphan has no
# settings file left, and that is when the answer matters most.
project_first_port() {
    docker ps -a --filter "label=com.docker.compose.project=$1" --format '{{.Ports}}' 2>/dev/null \
        | sed -n 's/.*[0-9.:]*:\([0-9]\{1,5\}\)->.*/\1/p' | head -1
}

# One line per compose project started from a worktree directory, tab-separated:
#   <project>	<working_dir>	<running containers>	<total containers>
# It includes projects whose directory no longer exists. It also includes projects of another
# checkout on this machine. The callers list those and never touch them.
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

# The compose project that a worktree uses: what create recorded, else the slug of its name.
worktree_project() {
    local project=""
    command -v jq >/dev/null 2>&1 \
        && project=$(jq -r '.env.COMPOSE_PROJECT_NAME // empty' "$1/.claude/settings.local.json" 2>/dev/null || true)
    [ -n "$project" ] || project=$(slugify "$(basename "$1")")
    printf '%s' "$project"
}

# The port that create recorded for a worktree, else empty.
worktree_recorded_port() {
    command -v jq >/dev/null 2>&1 || return 0
    jq -r --arg v "$WORKTREE_PORT_VAR" '.env[$v] // empty' "$1/.claude/settings.local.json" 2>/dev/null || true
}

# Stop every container of a project, by label. `docker compose stop` wants a compose file that
# an orphan no longer has.
stop_project() {
    local ids
    ids=$(docker ps -q --filter "label=com.docker.compose.project=$1" 2>/dev/null || true)
    [ -n "$ids" ] || return 0
    # shellcheck disable=SC2086  # deliberate word-splitting of an id list
    docker stop -t 10 $ids >&2 2>&1 || true
}

project_networks() {
    docker network ls -q --filter "label=com.docker.compose.project=$1" 2>/dev/null || true
}

# Remove each network that still carries a project label. Retry while the last containers
# let go. `docker compose down` can warn about a network in use and still exit 0. A leaked
# network holds a subnet, and a drained address pool stops new stacks.
remove_project_networks() {
    local project=$1 attempt nets names
    for (( attempt = 1; attempt <= WORKTREE_NETWORK_RM_TRIES; attempt++ )); do
        nets=$(project_networks "$project")
        [ -n "$nets" ] || return 0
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

# Destroy a project: containers, networks, volumes, built images. Run `docker compose down`
# first when the directory still exists, because it handles networks best. Then sweep by label,
# because an orphan has no compose file left to read.
nuke_project() {
    local project=$1 dir=${2:-} ids
    if [ -n "$dir" ] && [ -d "$dir" ]; then
        ( cd "$dir" && docker compose -p "$project" down --volumes --remove-orphans --rmi local ) >&2 2>&1 || true
    fi
    ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086  # deliberate word-splitting of an id list
    [ -z "$ids" ] || docker rm -f $ids >&2 2>&1 || true
    remove_project_networks "$project"
    ids=$(docker volume ls -q --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086
    [ -z "$ids" ] || docker volume rm $ids >&2 2>&1 || true
    ids=$(docker images -q --filter "label=com.docker.compose.project=$project" 2>/dev/null || true)
    # shellcheck disable=SC2086
    [ -z "$ids" ] || docker rmi $ids >&2 2>&1 || true
}
