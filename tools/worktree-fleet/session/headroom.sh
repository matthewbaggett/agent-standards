#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# SessionStart hook — say so when the Docker VM is running out of room, and name
# what is worth culling rather than reporting a number.
#
# A worktree stack is five containers and four volumes, and the fleet grows with
# sessions *worked* rather than with work in flight (scripts/worktree/fleet.sh).
# Nothing anywhere in startup looked at what that costs, so the first sign of a
# full VM was a build failing for a reason that had nothing to do with the build.
#
# **It warns; it never refuses.** Blocking a session start on a disk threshold
# would make the tool unusable at exactly the moment you need it to clear space,
# and the thing that actually frees room — `make reap` — has to be run from a
# session. See docs/worktrees.md.
#
# stdin:  {"session_id": "...", "cwd": "...", "source": "startup"|"resume"|...}
# stdout: nothing. Everything the user sees goes to fd 3 (see common.sh) so this
#         hook never injects into the model's context.
#
# Never fatal, and silent while there is headroom. Every path exits 0.
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$HERE/../worktree/common.sh"

INPUT=$(cat 2>/dev/null || true)
HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)

ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}" 2>/dev/null || true)
[ -n "$ROOT" ] && [ -d "$ROOT" ] || exit 0

# ── thresholds ───────────────────────────────────────────────────────────────
#
# Recorded here rather than inferred, and overridable, because none of them are
# derivable from anything: they are judgements about this machine class (a
# Docker Desktop VM with a fixed disk allocation) and they should be arguable.
#
#   STACKS   one stack is five containers; past this the VM is mostly other
#            people's sessions. 8 × 5 = 40 containers before anything you are
#            actually working on.
#   DISK     what `docker system df` accounts for — images, containers, volumes
#            and build cache — as a share of the VM's disk. Docker Desktop's
#            disk is thin-provisioned and does not shrink, so this is the number
#            that ends a session, and it ends it as a build error.
#   VM_DISK  the VM's disk size in GB. Not discoverable through the Engine API
#            (`docker info` reports CPU and memory but no filesystem), so it is
#            a setting rather than a reading — see "what this does not measure".
HEADROOM_MAX_STACKS=${HEADROOM_MAX_STACKS:-8}
HEADROOM_MAX_DISK_PCT=${HEADROOM_MAX_DISK_PCT:-75}
HEADROOM_VM_DISK_GB=${HEADROOM_VM_DISK_GB:-256}

# How long a disk reading stays good for. `docker system df` walks every image
# layer, container and volume; it was 6.0s when this was written and **4m10s**
# on the same machine two months later, against 0.055s for `docker info`. It
# scales with the fleet, so treat any figure here as a floor. Far too slow to pay
# on every session start, and the number it returns moves in hours rather than
# minutes. So it is cached, and refreshed *after* the warning is decided, in the
# background, for the next session to read.
HEADROOM_DISK_TTL=${HEADROOM_DISK_TTL:-3600}

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/someones-worktrees"
DISK_CACHE="$STATE_DIR/docker-disk-bytes"

docker info >/dev/null 2>&1 || exit 0

# ── the cheap readings ───────────────────────────────────────────────────────

# One call for all of it: NCPU and MemTotal are the VM's allocation, the two
# container counts are what is on it right now.
read -r ncpu mem_total containers running <<EOF
$(docker info --format '{{.NCPU}} {{.MemTotal}} {{.Containers}} {{.ContainersRunning}}' 2>/dev/null)
EOF
[ -n "${ncpu:-}" ] || exit 0

# The fleet size, counted off the filesystem rather than out of docker: a
# worktree whose stack has been stopped still holds a checkout, a port claim and
# four volumes, and it is exactly as reapable as a running one.
stacks=0
for dir in "$ROOT"/.claude/worktrees/*; do
    [ -d "$dir" ] && stacks=$((stacks + 1))
done

# ── the cached disk reading ──────────────────────────────────────────────────

disk_bytes=
if [ -r "$DISK_CACHE" ]; then disk_bytes=$(cat "$DISK_CACHE" 2>/dev/null || true); fi
case ${disk_bytes:-x} in ''|*[!0-9]*) disk_bytes= ;; esac

# `mtime_of` comes from common.sh, and probes GNU stat before BSD stat for the
# reason recorded there: `stat -f %m` *succeeds* on Linux with a filesystem
# report, so a BSD-first probe never reaches the fallback. Reading it back here
# by hand is what made this cache permanently cold on a Linux host — `cache_age`
# returned nothing, the comparison below errored, and `refresh_disk` stayed set,
# so every session start paid for a fresh `docker system df`.
cache_age() {
    local now mtime
    now=$(date +%s)
    # common.sh owns the GNU/BSD split — the two `stat` dialects cannot be
    # chained with `||`, see mtime_of(). Guard against a non-numeric result
    # anyway, the same way $disk_bytes is guarded above — belt and braces
    # against whatever `mtime_of` hands back if the file vanished mid-read.
    mtime=$(mtime_of "$DISK_CACHE")
    case ${mtime:-x} in ''|*[!0-9]*) mtime=0 ;; esac
    echo $((now - mtime))
}

refresh_disk=1
if [ -n "$disk_bytes" ] && [ "$(cache_age)" -lt "$HEADROOM_DISK_TTL" ]; then refresh_disk=; fi

# ── the verdict ──────────────────────────────────────────────────────────────

warnings=
if [ "$stacks" -ge "$HEADROOM_MAX_STACKS" ]; then
    warnings="$warnings  $stacks worktree stacks on a ${ncpu}-core, $((mem_total / 1073741824))GB VM (threshold $HEADROOM_MAX_STACKS) — $running of $containers containers running"$'\n'
fi

if [ -n "$disk_bytes" ]; then
    disk_gb=$((disk_bytes / 1073741824))
    disk_pct=$((disk_gb * 100 / HEADROOM_VM_DISK_GB))
    if [ "$disk_pct" -ge "$HEADROOM_MAX_DISK_PCT" ]; then
        warnings="$warnings  docker is holding ${disk_gb}GB of the VM's ${HEADROOM_VM_DISK_GB}GB (${disk_pct}%, threshold ${HEADROOM_MAX_DISK_PCT}%)"$'\n'
    fi
fi

if [ -n "$warnings" ]; then
    log "worktree fleet: not much room left"
    printf '%s' "$warnings" >&3

    # The named half. `reap --dry-run` is the same decision `make reap` makes —
    # landed branch, idle ≥ WORKTREE_IDLE_DAYS, clean tree — so what it prints is
    # what is genuinely collectable, not a guess at what looks old. ~1.5s, and
    # only paid on the session that is already in trouble.
    #
    # --keep fences off the worktree this session is starting in, exactly as
    # reap-stacks.sh does: its branch may well have landed already.
    #
    # No redirection: fleet.sh opens its own fd 3 through common.sh and writes
    # there. Pointing fd 2 at /dev/null here would silently take fd 3 with it on
    # every headless run, because common.sh falls back to `exec 3>&2`.
    "$HERE/../worktree/fleet.sh" reap --dry-run --keep "${HOOK_CWD:-$PWD}" || true
    log "  make reap        collect them"
    log "  make stacks      see the whole fleet"
fi

# ── refresh the cache for the next session ───────────────────────────────────
#
# Backgrounded, and every inherited descriptor closed with it. `&` alone is not
# detachment: a hook's fd 3 falls back to `exec 3>&2` when there is no tty
# (common.sh), and fd 2 is a pipe the harness reads to EOF. A child holding the
# write end keeps that pipe open after this script exits, so the session start
# waits on a job it was told not to wait for — and goes on waiting until the
# hook's own timeout kills it.
#
# That is not a 6-second cost. `docker system df` stats every layer, container
# and volume, and on a fleet of this size — 290 images, 236 volumes, 13GB of
# worktrees — it was measured at **4m10s**, against 0.055s for `docker info`. So
# the leak spent the hook's whole 60s budget, on every single session start, on a
# number nobody was reading yet. Hence `3>&- <&-`: stdout and stderr are already
# redirected, fd 3 and stdin are what was left holding the door.
if [ -n "$refresh_disk" ]; then
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    (
        total=$(docker system df --format '{{.Size}}' 2>/dev/null \
            | awk '
                /GB$/  { sum += $1 * 1073741824 }
                /MB$/  { sum += $1 * 1048576 }
                /kB$/  { sum += $1 * 1024 }
                END    { printf "%d", sum }')
        case ${total:-0} in ''|0) exit 0 ;; esac
        printf '%s' "$total" > "$DISK_CACHE.tmp" && mv "$DISK_CACHE.tmp" "$DISK_CACHE"
    ) >/dev/null 2>&1 3>&- <&- &
fi

exit 0
