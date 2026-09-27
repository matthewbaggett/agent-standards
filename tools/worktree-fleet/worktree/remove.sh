#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# WorktreeRemove hook — tears the worktree down completely: compose project,
# volumes, stray listeners, the worktree itself, and the branch if it has landed.
# See docs/worktrees.md.
#
# stdin: {"worktree_path": "..."}
set -euo pipefail

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"

INPUT=$(cat)
WT=$(printf '%s' "$INPUT" | jq -r '.worktree_path // empty')
[ -n "$WT" ] || die "no worktree_path on stdin"
[ -d "$WT" ] || die "worktree_path '$WT' is not a directory"

ROOT=$(repo_root "$WT")

# Refuse anything that isn't one of ours — this script deletes volumes and
# branches, so it should never be pointed at the main checkout by a malformed path.
case $WT in
    "$ROOT"/.claude/worktrees/*) ;;
    *) die "refusing to remove '$WT' — not under .claude/worktrees/" ;;
esac

SETTINGS="$WT/.claude/settings.local.json"
PORT=$(jq -r '.env.APP_PORT // empty' "$SETTINGS" 2>/dev/null || true)
PROJECT=$(worktree_project "$WT")
BRANCH=$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)

log ""
log "  removing  ${BRANCH:-<detached>}"
log "  path      $WT"
log ""

step() { log "  → $1"; }

bg_start
trap 'rm -rf "$WORKTREE_BG_DIR"' EXIT

# The docker teardown is the slow part and touches nothing the git-side work
# needs, so it runs in the background while the foreground kills stray listeners
# and works out whether the branch has landed. It has to finish before the
# worktree directory is removed, though — `docker compose down` reads its compose
# files out of $WT — so the join comes before `git worktree remove`.
#
# Each worktree is its own compose project with its own database volume, so -v is
# the only way the data actually goes away. --rmi local drops the image compose
# built for `app` (untagged, worthless once the worktree that built it is gone)
# without touching pulled images like postgres:*-alpine that other stacks share.
branch_docker() {
    step "docker compose down (containers, networks, volumes, built images)"
    ( cd "$WT" && APP_PORT="${PORT:-7500}" \
        docker compose -p "$PROJECT" down --volumes --remove-orphans --rmi local ) >&3 2>&1 \
        || log "    ! compose teardown failed — check: docker compose -p $PROJECT ps -a"

    # …and clean up after it: compose gives up on a network whose containers are
    # still detaching, warns, and exits 0 regardless. Leaked networks each pin a
    # subnet of Docker's address pool, so left alone this eventually stops new
    # worktree stacks starting.
    step "removing leftover project networks"
    remove_project_networks "$PROJECT"
}

DOCKER_UP=
if docker info >/dev/null 2>&1; then
    DOCKER_UP=1
    run_branch docker branch_docker
else
    log "  → docker not running, skipping compose teardown"
fi

# A `symfony serve` outside the compose stack keeps the port for itself. The
# worktree's fixed port is freed so re-creating it can bind it again; an unset
# one drops out of the loop on its own. (There used to be a second, $HUB_PORT,
# back when the Mercure hub had its own container. It has been embedded in the
# app container since, and referencing it here left this script dying on
# `unbound variable` under `set -u` — after the compose teardown but before the
# worktree or the branch was ever removed.)
for P in $PORT; do
    PIDS=$(lsof -ti tcp:"$P" -sTCP:LISTEN 2>/dev/null || true)
    if [ -n "$PIDS" ]; then
        step "stopping leftover listeners on port $P ($(printf '%s' "$PIDS" | tr '\n' ' '))"
        printf '%s\n' "$PIDS" | xargs kill 2>/dev/null || true
    fi
done

# Unmerged work is not this hook's to throw away — `landed_base` (common.sh) is
# the shared answer to "is there anything here to lose?", and the same one the
# reaper destroys on. Computed here, off $ROOT, while the docker branch runs; it
# needs neither the containers nor the worktree directory.
CONTAINED_IN=$(landed_base "$ROOT" "$BRANCH" || true)

# The worktree directory can only go once compose has finished reading from it.
[ -n "$DOCKER_UP" ] && join_branch docker

step "removing worktree"
git -C "$ROOT" worktree remove --force "$WT" >&3 2>&1 || die "git worktree remove failed"
git -C "$ROOT" worktree prune >&3 2>&1 || true

if [ -n "$BRANCH" ] && [ "$BRANCH" != HEAD ]; then
    if [ -n "$CONTAINED_IN" ]; then
        git -C "$ROOT" branch -D "$BRANCH" >/dev/null 2>&1 \
            && step "deleted $BRANCH (already in $CONTAINED_IN)"
    else
        log "  → kept branch $BRANCH — it has commits not in main"
        log "    delete it anyway with:  git branch -D $BRANCH"
    fi
fi

log ""
