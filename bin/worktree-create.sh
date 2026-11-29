#!/usr/bin/env bash
# Creates a worktree under <main checkout>/.claude/worktrees/ and makes it workable.
#
# A person runs it by hand. It is not wired to a hook, because a WorktreeCreate hook replaces
# Claude Code's own worktree creation. A project may wire it that way on purpose.
#
# What it does, in order:
#   1. Fetches origin and fast-forwards the default branch.
#   2. Names the branch <type>/<short-description> and cuts it from origin's default branch.
#      It resumes a branch that already exists locally or on origin.
#   3. Initialises submodules, when the project has any.
#   4. Links the files named in $WORKTREE_LINK_FILES from the main checkout.
#   5. Creates the project state file in the main checkout when it is missing, excludes it from
#      git, and links it into the worktree. See bin/project-state.sh.
#   6. Runs the project's setup script, when it has one.
#   7. Assigns a dev port and a compose project name, when the project has a compose file.
#      It writes both into the worktree's .claude/settings.local.json.
#
# A project with no compose file gets steps 1 to 6 only. Nothing here names a project, a compose
# file, or a port.
#
# Usage:  bin/worktree-create.sh <name>
#         echo '{"name": "...", "cwd": "..."}' | bin/worktree-create.sh      (the hook form)
# stdout: the absolute worktree path, and nothing else.
# stderr: progress.
# env:    WORKTREE_SETUP_SCRIPT  a script to run inside the new worktree. Default:
#                                <main checkout>/.claude/worktree-setup.sh, when it is executable.
#                                It gets WORKTREE_PATH, WORKTREE_ROOT, and WORKTREE_BRANCH.
#         WORKTREE_LINK_FILES    paths relative to the main checkout, separated by spaces. Each
#                                becomes a symlink in the worktree. Use it for local secrets.
#                                A copy would diverge, and would vanish with the worktree.
#         The variables in bin/worktree-common.sh also apply.
# Exit:   0 when the worktree is ready, 1 when it is not.
set -euo pipefail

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

NAME=${1:-}
HOOK_CWD=""
if [ -z "$NAME" ] && [ ! -t 0 ]; then
    command -v jq >/dev/null 2>&1 || die "jq is needed to read the hook JSON"
    INPUT=$(cat)
    NAME=$(printf '%s' "$INPUT" | jq -r '.name // empty')
    HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
fi
[ -n "$NAME" ] || die "usage: worktree-create.sh <name>"

command -v git >/dev/null 2>&1 || die "git is not installed"
ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}") || die "not inside a git repository"
DEFAULT=$(default_branch "$ROOT")

# Branch names follow <type>/<short-description>. Claude's default `claude/<slug>` does not, so
# derive a conforming name up front.
infer_type() {
    case $1 in
        *fix*|*bug*|*broken*|*repair*|*regression*) printf 'fix' ;;
        *doc*|*readme*|*guide*)                     printf 'docs' ;;
        *chore*|*bump*|*upgrade*|*dep*|*lint*|*cleanup*|*tidy*) printf 'chore' ;;
        *)                                          printf 'feature' ;;
    esac
}

case $NAME in
    feature/*|fix/*|docs/*|chore/*) TYPE=${NAME%%/*}; DESC=${NAME#*/} ;;
    feature-*|fix-*|docs-*|chore-*) TYPE=${NAME%%-*}; DESC=${NAME#*-} ;;
    *)                              TYPE=$(infer_type "$(slugify "$NAME")"); DESC=$NAME ;;
esac
DESC=$(slugify "$DESC")
[ -n "$DESC" ] || die "worktree name '$NAME' slugifies to nothing"
BRANCH="$TYPE/$DESC"

# The directory is the slug alone. A stable name keeps the port and the compose project name
# stable. Add a number only on a real collision.
WT="$ROOT/.claude/worktrees/$DESC"
N=2
while [ -e "$WT" ]; do
    WT="$ROOT/.claude/worktrees/$DESC-$N"
    N=$(( N + 1 ))
done

log ""
log "  worktree  $BRANCH"
log "  path      $WT"
log ""

step() { log "  -> $1"; }

step "fetching from origin"
fetch_origin "$ROOT"

step "refreshing local $DEFAULT"
fast_forward "$ROOT" "$DEFAULT"

if git -C "$ROOT" rev-parse --verify --quiet "origin/$DEFAULT" >/dev/null; then
    BASE="origin/$DEFAULT"
elif git -C "$ROOT" rev-parse --verify --quiet "$DEFAULT" >/dev/null; then
    BASE=$DEFAULT
else
    BASE=HEAD
fi

step "creating worktree"
mkdir -p "$ROOT/.claude/worktrees"
if git -C "$ROOT" rev-parse --verify --quiet "refs/heads/$BRANCH" >/dev/null; then
    # Resume a branch that outlived its worktree. Catch it up to origin first.
    fast_forward "$ROOT" "$BRANCH"
    log "    base $BRANCH ($(git -C "$ROOT" rev-parse --short "$BRANCH"))"
    git -C "$ROOT" worktree add "$WT" "$BRANCH" >&2 2>&1 || die "git worktree add failed"
elif git -C "$ROOT" rev-parse --verify --quiet "refs/remotes/origin/$BRANCH" >/dev/null; then
    log "    base origin/$BRANCH ($(git -C "$ROOT" rev-parse --short "origin/$BRANCH"))"
    git -C "$ROOT" worktree add -b "$BRANCH" "$WT" "origin/$BRANCH" >&2 2>&1 || die "git worktree add failed"
else
    log "    base $BASE ($(git -C "$ROOT" rev-parse --short "$BASE"))"
    git -C "$ROOT" worktree add -b "$BRANCH" "$WT" "$BASE" >&2 2>&1 || die "git worktree add failed"
fi

# A submodule clone can finish with no files checked out: the index then lists every file
# as staged for deletion, `git submodule update` sees the pinned commit as present and does
# nothing, and the directory stays empty. The import of CLAUDE.md and every bin/ symlink then
# dangle. This fills such a submodule from its own HEAD. It touches no submodule that has files.
repair_empty_submodules() {
    local wt=$1 path
    [ -f "$wt/.gitmodules" ] || return 0
    while IFS= read -r path; do
        [ -n "$path" ] && [ -e "$wt/$path/.git" ] || continue
        [ -z "$(find "$wt/$path" -mindepth 1 -maxdepth 1 ! -name .git -print -quit)" ] || continue
        git -C "$wt/$path" rev-parse --verify -q HEAD >/dev/null 2>&1 || continue
        git -C "$wt/$path" reset -q --hard HEAD >/dev/null 2>&1
    done < <(git config -f "$wt/.gitmodules" --get-regexp '^submodule\..*\.path$' | awk '{print $2}')
}

if [ -f "$WT/.gitmodules" ]; then
    step "initialising submodules"
    git -C "$WT" submodule update --init --recursive --jobs 8 >&2 2>&1 \
        || log "    ! submodule init failed. Run it by hand in $WT."
    repair_empty_submodules "$WT"
fi

if [ -n "${WORKTREE_LINK_FILES:-}" ]; then
    step "linking local files to the main checkout"
    for f in $WORKTREE_LINK_FILES; do
        mkdir -p "$(dirname "$WT/$f")"
        ln -sf "$ROOT/$f" "$WT/$f"
    done
fi

# The project state file lives in the main checkout. Create it when it is missing, keep it out
# of git, and link it into the worktree. The helper sits beside this script.
if [ -x "$HERE/project-state.sh" ]; then
    step "linking the project state file"
    if STATE=$("$HERE/project-state.sh" init 2>/dev/null) && [ -f "$STATE" ]; then
        ln -sf "$STATE" "$WT/$(basename "$STATE")"
    else
        log "    ! could not prepare the project state file. Run bin/project-state.sh init by hand."
    fi
else
    log "    ! bin/project-state.sh is not beside this script. Skipped the project state file."
fi

SETUP=${WORKTREE_SETUP_SCRIPT:-}
[ -n "$SETUP" ] || { [ -x "$ROOT/.claude/worktree-setup.sh" ] && SETUP="$ROOT/.claude/worktree-setup.sh"; } || true
if [ -n "$SETUP" ]; then
    [ -x "$SETUP" ] || die "setup script '$SETUP' cannot run. The worktree stays at $WT"
    step "running the setup script"
    ( cd "$WT" && WORKTREE_PATH=$WT WORKTREE_ROOT=$ROOT WORKTREE_BRANCH=$BRANCH "$SETUP" ) >&2 2>&1 \
        || die "setup script failed. The worktree stays at $WT"
fi

PORT=""
if has_compose_stack "$WT"; then
    if command -v jq >/dev/null 2>&1; then
        PROJECT=$(slugify "$(basename "$WT")")
        PORT=$(worktree_port "$BRANCH" "$ROOT" app)
        SETTINGS="$WT/.claude/settings.local.json"
        step "assigning port $PORT ($WORKTREE_PORT_VAR) and compose project $PROJECT"
        mkdir -p "$(dirname "$SETTINGS")"
        [ -f "$SETTINGS" ] || cp "$ROOT/.claude/settings.local.json" "$SETTINGS" 2>/dev/null || printf '{}\n' >"$SETTINGS"
        TMP=$(mktemp)
        # Compose reads the real environment. The env block reaches every Bash call that Claude
        # makes in this worktree, and no tracked file changes.
        jq --arg v "$WORKTREE_PORT_VAR" --arg port "$PORT" --arg project "$PROJECT" \
            '.env = ((.env // {}) + {($v): $port, COMPOSE_PROJECT_NAME: $project})' \
            "$SETTINGS" >"$TMP" && mv "$TMP" "$SETTINGS"
    else
        log "    ! jq is not installed. Skipped the port and project assignment."
    fi
fi

log ""
log "  ready - branch $BRANCH"
if [ -n "$PORT" ]; then
    log "  outside Claude, export the env first:  export $WORKTREE_PORT_VAR=$PORT COMPOSE_PROJECT_NAME=$PROJECT"
fi
log ""

printf '%s\n' "$WT"
