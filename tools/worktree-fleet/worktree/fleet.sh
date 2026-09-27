#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# The worktree stack fleet: what is running, and collecting what nobody wants.
# See docs/worktrees.md.
#
#   ./scripts/worktree/fleet.sh list             # make stacks
#   ./scripts/worktree/fleet.sh reap             # make reap
#   ./scripts/worktree/fleet.sh reap --dry-run   # make reap-dry
#   ./scripts/worktree/fleet.sh reap --quiet     # the SessionStart hook
#
# A worktree stack is five containers and four volumes, so the fleet grows with
# sessions worked rather than with work in flight. `list` is the only way to see
# it; `reap` is the only thing that ever collects a stack whose session crashed,
# or whose worktree was deleted by some route other than the WorktreeRemove hook.
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$HERE/common.sh"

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

ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-$PWD}")
WORKTREES="$ROOT/.claude/worktrees"

ROWS=$(mktemp)
PROJECTS=$(mktemp)
trap 'rm -f "$ROWS" "$PROJECTS"' EXIT

# Never reap the worktree the caller is sitting in. $PWD covers `make reap` from
# inside one; --keep covers the SessionStart hook, whose cwd is the session's.
# Newline-delimited, because a checkout path may contain spaces.
KEEP="$KEEP$PWD"$'\n'

# True when $1 is, or contains, a path the caller is working in. A here-doc
# rather than a pipe, so the loop runs in this shell and its answer survives.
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

docker_up() { docker info >/dev/null 2>&1; }

# ── inventory ────────────────────────────────────────────────────────────────
#
# Two directions, merged on the worktree path. Docker's containers are the only
# thing that reveals an orphan; the directories on disk are the only thing that
# reveals a worktree whose stack was never started or has already been brought
# down — which still holds a port claim and a checkout.
#
# Rows are tab-separated:  kind  project  state  port  idle  branch  landed  path
#   kind    worktree (ours, still on disk) | orphan (ours, gone)
#           | stale (a directory git has no worktree for) | foreign (another checkout)
#   state   running | stopped | none (no containers at all)
#   landed  the base the branch is already contained in, or "-"
#   idle    whole days since the worktree was last worked in, or "?"

fleet_rows() {
    local row project dir running total kind state port idle branch landed

    : > "$PROJECTS"
    if docker_up; then docker_worktree_projects > "$PROJECTS"; fi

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

        # A directory here is not proof of a worktree: `git worktree remove` can
        # leave one behind (an editor's .idea/ is enough), and `git -C` inside it
        # then resolves *upward* to the main checkout and answers with main's
        # branch — which reads as landed, and would have this sweep trying to
        # remove a worktree git has never heard of. Only a real one has a .git.
        kind=stale
        branch=
        landed=
        if [ -e "$dir/.git" ]; then
            kind=worktree
            branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
            landed=$(landed_base "$ROOT" "$branch" || true)
        fi

        port=$(jq -r '.env.APP_PORT // empty' "$dir/.claude/settings.local.json" 2>/dev/null || true)
        if [ -z "$port" ]; then port=$(project_app_port "$project"); fi
        idle=$(worktree_idle_days "$dir" || true)

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$kind" "$project" "$state" "${port:--}" "${idle:-?}" \
            "${branch:-<detached>}" "${landed:--}" "$dir"
    done

    # Stacks docker knows about whose directory is not a live worktree of ours.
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
        port=$(project_app_port "$project")

        printf '%s\t%s\t%s\t%s\t%s\t-\t-\t%s\n' \
            "$kind" "$project" "$state" "${port:--}" "${idle:-?}" "$dir"
    done < "$PROJECTS"
}

# ── list ─────────────────────────────────────────────────────────────────────

cmd_list() {
    docker_up || log "  ! docker is not running — container state is unknown"
    {
        printf 'KIND\tPROJECT\tSTATE\tPORT\tIDLE\tBRANCH\tLANDED\tPATH\n'
        fleet_rows | sed "s#$WORKTREES/#…/#"
    } | awk -F'\t' '{ printf "  %-8s %-38s %-8s %-6s %-5s %-44s %-11s %s\n", $1, $2, $3, $4, $5, $6, $7, $8 }' >&3

    log ""
    log "  IDLE is whole days since anything last happened in that worktree."
    log "  make reap: landed branch + idle ≥ ${WORKTREE_IDLE_DAYS}d + clean tree → destroyed;"
    log "             unlanded or dirty → stopped at most; foreign → never touched."
    log ""
}

# ── reap ─────────────────────────────────────────────────────────────────────

ACTED=
say() { ACTED=1; log "$1"; }
would() { if [ -n "$DRY_RUN" ]; then printf 'would '; fi; }

# Full teardown stays remove.sh's job — one definition of what removing a
# worktree means, whether a person asked for it or this sweep did.
reap_worktree() {
    jq -n --arg p "$1" '{worktree_path: $p}' | "$HERE/remove.sh" \
        || log "    ! teardown failed for $2 — check: docker compose -p $2 ps -a"
}

cmd_reap() {
    local kind project state port idle branch landed path

    if ! docker_up; then
        [ -n "$QUIET" ] || log "  docker is not running — nothing to reap"
        return 0
    fi

    # Collected up front and read back on a private fd: the actions below run
    # git and docker, and a loop reading its rows on stdin would feed them to
    # the first thing that reads it.
    fleet_rows > "$ROWS"

    while IFS=$'\t' read -r kind project state port idle branch landed path <&9; do
        [ "$kind" != foreign ] || continue
        if is_edge_project "$project"; then continue; fi
        if kept "$path"; then continue; fi

        # "?" means the age could not be established. A missing answer is not a
        # licence to delete anything, so it reads as young.
        case $idle in ''|*[!0-9]*) continue ;; esac
        [ "$idle" -ge "$WORKTREE_IDLE_DAYS" ] || continue

        if [ "$kind" = orphan ]; then
            say "  → $(would)destroying orphan $project (idle ${idle}d, worktree $path is gone)"
            [ -n "$DRY_RUN" ] || nuke_project "$project" "$path"
            continue
        fi

        # A directory git has no worktree for has no branch to check, so there is
        # no way to tell whether anything in it is worth keeping. Free the RAM
        # and leave the files for a person — `make stacks` names it.
        if [ "$kind" = stale ]; then
            if [ "$state" = running ]; then
                say "  → $(would)stopping $project (idle ${idle}d, $path is not a worktree — left on disk)"
                [ -n "$DRY_RUN" ] || stop_project "$project"
            fi
            continue
        fi

        # Uncommitted work outranks a landed branch: that the branch merged says
        # nothing about the file somebody left half-edited on top of it.
        if [ -n "$(git -C "$path" status --porcelain 2>/dev/null)" ]; then
            if [ "$state" = running ]; then
                say "  → $(would)stopping $project (idle ${idle}d, kept — uncommitted changes)"
                [ -n "$DRY_RUN" ] || stop_project "$project"
            fi
            continue
        fi

        if [ "$landed" != - ] && [ -n "$landed" ]; then
            say "  → $(would)removing $project — $branch landed in $landed, idle ${idle}d"
            [ -n "$DRY_RUN" ] || reap_worktree "$path" "$project"
        elif [ "$state" = running ]; then
            say "  → $(would)stopping $project (idle ${idle}d, $branch not in main — kept)"
            [ -n "$DRY_RUN" ] || stop_project "$project"
        fi
    done 9< "$ROWS"

    if [ -n "$ACTED" ]; then
        log ""
    elif [ -z "$QUIET" ]; then
        log "  nothing to reap — no landed worktree has been idle ${WORKTREE_IDLE_DAYS}d or more"
        log ""
    fi
}

case $MODE in
    list) cmd_list ;;
    reap) cmd_reap ;;
    *)    die "usage: fleet.sh [list|reap] [--dry-run] [--quiet] [--keep <path>]" ;;
esac
