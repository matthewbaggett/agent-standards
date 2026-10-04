#!/usr/bin/env bash
# The worktree fleet: what exists, and collecting what nobody wants.
#
#   bin/worktree-fleet.sh list              Print every worktree stack
#   bin/worktree-fleet.sh reap              Collect stacks that nobody will come back to
#   bin/worktree-fleet.sh reap --dry-run    Say what reap would do, and do nothing
#   bin/worktree-fleet.sh reap --quiet      The SessionStart form. Silent when idle
#   --keep <path>                           Never reap this path. Repeat it for more paths
#
# bin/reap-stacks.sh runs `reap --quiet --keep <session cwd>` on SessionStart. It finds this
# script as <main checkout>/.claude/hooks/worktree-fleet.sh, which the installer links, or as
# $SESSION_FLEET_SCRIPT, or as <main checkout>/scripts/worktree/fleet.sh.
#
# A worktree stack can be five containers and four volumes, so the fleet grows with the sessions
# worked, not with the work in flight. `list` is the way to see it. `reap` is the way to collect
# a stack whose session crashed, or whose worktree went by another route than
# bin/worktree-remove.sh.
#
# Reap rules:
#   landed branch, idle for $WORKTREE_IDLE_DAYS or more, clean tree  -> removed
#   unlanded or dirty, idle that long, containers running             -> stopped, kept
#   orphan (its worktree is gone), idle that long                     -> destroyed
#   foreign (another checkout's stack)                                -> never touched
#   a worktree that the caller works in                               -> never touched
#
# A project with no docker stack gets a silent exit 0 from `reap`. `reap --quiet` exits 0 on
# every path, because a hook must never fail a session.
#
# stdout: nothing. The table and the messages go to stderr.
# env:    The variables in bin/worktree-common.sh apply.
set -uo pipefail

# The installer may link this script into .claude/hooks/. Follow the link to find the helpers.
SRC=${BASH_SOURCE[0]}
while [ -L "$SRC" ]; do
    d=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
    SRC=$(readlink "$SRC")
    case $SRC in /*) ;; *) SRC="$d/$SRC" ;; esac
done
HERE=$(cd -P -- "$(dirname -- "$SRC")" && pwd)
# shellcheck source=bin/worktree-common.sh
. "$HERE/worktree-common.sh"

MODE=${1:-list}
shift || true

DRY_RUN=
QUIET=
KEEP=
while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        --quiet)   QUIET=1 ;;
        --keep)    shift; [ -n "${1:-}" ] || die "--keep needs a path"; KEEP="$KEEP$1"$'\n' ;;
        *)         die "unknown option '$1'" ;;
    esac
    shift
done

# In quiet mode every failure is silent, and the exit is 0.
if [ -n "$QUIET" ]; then
    die() { exit 0; }
    exec 2>/dev/null
fi

command -v git >/dev/null 2>&1 || die "git is not installed"
ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-$PWD}") || die "not inside a git repository"
WORKTREES="$ROOT/.claude/worktrees"

ROWS=$(mktemp)
PROJECTS=$(mktemp)
trap 'rm -f "$ROWS" "$PROJECTS"' EXIT

# Never reap the worktree that the caller sits in. $PWD covers a run from inside one. --keep
# covers the SessionStart hook, whose cwd is the session's. One path per line, because a path may
# hold spaces.
KEEP="$KEEP$PWD"$'\n'

# True when $1 is, or holds, a path that the caller works in.
kept() {
    local k found=1
    while IFS= read -r k; do
        [ -n "$k" ] || continue
        case $k in "$1"|"$1"/*) found=0 ;; esac
    done <<EOF
$KEEP
EOF
    return $found
}

# --- Inventory -----------------------------------------------------------------
#
# Two directions, merged on the worktree path. Docker's containers are the only thing that
# reveals an orphan. The directories on disk are the only thing that reveals a worktree whose
# stack never started or has come down. That worktree still holds a port claim and a checkout.
#
# Rows are tab-separated:  kind  project  state  port  idle  branch  landed  path
#   kind    worktree (ours, on disk) | orphan (ours, gone)
#           | stale (a directory that git has no worktree for) | foreign (another checkout)
#   state   running | stopped | none (no containers)
#   landed  the base that the branch is already in, or "-"
#   idle    whole days since the worktree was last worked in, or "?"

fleet_rows() {
    local row project dir running total kind state port idle branch landed

    : >"$PROJECTS"
    if docker_up; then docker_worktree_projects >"$PROJECTS"; fi

    for dir in "$WORKTREES"/*; do
        [ -d "$dir" ] || continue
        row=$(awk -F'\t' -v d="$dir" '$2 == d { print; exit }' "$PROJECTS")
        if [ -n "$row" ]; then
            project=$(printf '%s' "$row" | cut -f1)
            running=$(printf '%s' "$row" | cut -f3)
            total=$(printf '%s' "$row" | cut -f4)
        else
            project=$(worktree_project "$dir")
            running=0
            total=0
        fi

        state=none
        if [ "$total" -gt 0 ]; then state=stopped; fi
        if [ "$running" -gt 0 ]; then state=running; fi

        # A directory is not proof of a worktree. `git worktree remove` can leave one behind,
        # and `git -C` inside it then resolves upward to the main checkout. Only a real
        # worktree has a .git.
        kind=stale
        branch=
        landed=
        if [ -e "$dir/.git" ]; then
            kind=worktree
            branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
            landed=$(landed_base "$ROOT" "$branch" || true)
        fi

        port=$(worktree_recorded_port "$dir")
        if [ -z "$port" ] && docker_up; then port=$(project_first_port "$project"); fi
        idle=$(worktree_idle_days "$dir" || true)

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$kind" "$project" "$state" "${port:--}" "${idle:-?}" \
            "${branch:-<detached>}" "${landed:--}" "$dir"
    done

    # Stacks that docker knows about, whose directory is not a live worktree of ours.
    while IFS=$'\t' read -r project dir running total; do
        [ -n "$project" ] || continue
        if is_edge_project "$project"; then continue; fi
        case $dir in
            "$WORKTREES"/*)
                [ ! -d "$dir" ] || continue
                kind=orphan
                ;;
            *) kind=foreign ;;
        esac

        state=stopped
        if [ "$running" -gt 0 ]; then state=running; fi
        idle=$(project_idle_days "$project" || true)
        port=$(project_first_port "$project")

        printf '%s\t%s\t%s\t%s\t%s\t-\t-\t%s\n' \
            "$kind" "$project" "$state" "${port:--}" "${idle:-?}" "$dir"
    done <"$PROJECTS"
}

# --- list ----------------------------------------------------------------------

cmd_list() {
    command -v docker >/dev/null 2>&1 && ! docker_up && log "  ! docker is not running. Container state is unknown."
    {
        printf 'KIND\tPROJECT\tSTATE\tPORT\tIDLE\tBRANCH\tLANDED\tPATH\n'
        fleet_rows | sed "s#$WORKTREES/#.../#"
    } | awk -F'\t' '{ printf "  %-8s %-38s %-8s %-6s %-5s %-44s %-11s %s\n", $1, $2, $3, $4, $5, $6, $7, $8 }' >&2

    log ""
    log "  IDLE is whole days since anything last happened in that worktree."
    log "  reap: landed branch, idle ${WORKTREE_IDLE_DAYS} days or more, clean tree -> removed."
    log "        unlanded or dirty -> stopped at most. foreign -> never touched."
    log ""
}

# --- reap ----------------------------------------------------------------------

ACTED=
say() { ACTED=1; log "$1"; }
would() { if [ -n "$DRY_RUN" ]; then printf 'would '; fi; }

# Full teardown stays bin/worktree-remove.sh's job. One definition of what removing a worktree
# means, whether a person asked for it or this sweep did.
reap_worktree() {
    if [ -n "$QUIET" ]; then
        "$HERE/worktree-remove.sh" "$1" </dev/null >/dev/null 2>&1 || true
        return 0
    fi
    "$HERE/worktree-remove.sh" "$1" </dev/null \
        || log "    ! teardown failed for $2. Check:  docker compose -p $2 ps -a"
}

cmd_reap() {
    local kind project state port idle branch landed path

    # No docker, no stack. Nothing to reap, and nothing to say.
    command -v docker >/dev/null 2>&1 || return 0
    if ! docker_up; then
        [ -n "$QUIET" ] || log "  docker is not running. Nothing to reap."
        return 0
    fi

    # Collect the rows first and read them back on fd 9. The actions below run git and docker,
    # and a loop that reads its rows on stdin would feed them to the first command that reads.
    fleet_rows >"$ROWS"

    while IFS=$'\t' read -r kind project state port idle branch landed path <&9; do
        [ "$kind" != foreign ] || continue
        if is_edge_project "$project"; then continue; fi
        if kept "$path"; then continue; fi

        # "?" means the age is unknown. A missing answer is no licence to delete, so it reads
        # as young.
        case $idle in ''|*[!0-9]*) continue ;; esac
        [ "$idle" -ge "$WORKTREE_IDLE_DAYS" ] || continue

        if [ "$kind" = orphan ]; then
            say "  -> $(would)destroying orphan $project (idle ${idle}d, worktree $path is gone)"
            [ -n "$DRY_RUN" ] || nuke_project "$project" "$path"
            continue
        fi

        # A directory that git has no worktree for has no branch to check. Free the memory and
        # leave the files for a person.
        if [ "$kind" = stale ]; then
            if [ "$state" = running ]; then
                say "  -> $(would)stopping $project (idle ${idle}d, $path is not a worktree. Left on disk)"
                [ -n "$DRY_RUN" ] || stop_project "$project"
            fi
            continue
        fi

        # Uncommitted work outranks a landed branch.
        if [ -n "$(git -C "$path" status --porcelain 2>/dev/null)" ]; then
            if [ "$state" = running ]; then
                say "  -> $(would)stopping $project (idle ${idle}d, kept: uncommitted changes)"
                [ -n "$DRY_RUN" ] || stop_project "$project"
            fi
            continue
        fi

        if [ "$landed" != - ] && [ -n "$landed" ]; then
            say "  -> $(would)removing $project: $branch landed in $landed, idle ${idle}d"
            [ -n "$DRY_RUN" ] || reap_worktree "$path" "$project"
        elif [ "$state" = running ]; then
            say "  -> $(would)stopping $project (idle ${idle}d, $branch is not in the default branch. Kept)"
            [ -n "$DRY_RUN" ] || stop_project "$project"
        fi
    done 9<"$ROWS"

    if [ -n "$ACTED" ]; then
        log ""
    elif [ -z "$QUIET" ]; then
        log "  nothing to reap. No landed worktree has been idle ${WORKTREE_IDLE_DAYS} days or more."
        log ""
    fi
    return 0
}

case $MODE in
    list) cmd_list ;;
    reap) cmd_reap ;;
    *)    die "usage: worktree-fleet.sh [list|reap] [--dry-run] [--quiet] [--keep <path>]" ;;
esac
exit 0
