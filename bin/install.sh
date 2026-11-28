#!/usr/bin/env bash
# The installer for a project that imports this repo as a submodule at .claude/agent-standards.
# It owns what "installed" means. `--check` reports each difference and changes nothing. That
# mode is what hooks/check-wiring.sh and the CI job call.
#
# It manages the recommended baseline only:
#
#   | Piece                                   | Install does                      |
#   |-----------------------------------------|-----------------------------------|
#   | .claude/hooks/vcs-guard.sh              | Symlinks it into the submodule    |
#   | .claude/hooks/mcp-write-guard.sh        | Symlinks it into the submodule    |
#   | .claude/hooks/check-local-credentials.sh| Symlinks it into the submodule    |
#   | .claude/hooks/check-workroot-branch.sh  | Symlinks it into the submodule    |
#   | .claude/hooks/triage-loop-stop.sh       | Symlinks it, and registers it as  |
#   |                                         | a Stop hook. It acts on a turn    |
#   |                                         | that /triage-loop started, no more|
#   | .claude/hooks/parallel-skills.sh        | Symlinks it, and registers it as  |
#   |                                         | a SessionStart hook. It acts only |
#   |                                         | with a parallel-skills.conf       |
#   | .claude/hooks/heal-main.sh              | Symlinks the five session scripts |
#   | .claude/hooks/refresh-main.sh           |                                   |
#   | .claude/hooks/reap-stacks.sh            | from bin/. They run on            |
#   | .claude/hooks/headroom.sh               | SessionStart and SessionEnd, and  |
#   | .claude/hooks/stop-stack.sh             | do nothing with no docker stack   |
#   | .claude/hooks/worktree-create.sh        | Symlinks the worktree scripts.    |
#   | .claude/hooks/worktree-remove.sh        | A person runs them, and no hook   |
#   | .claude/hooks/worktree-fleet.sh         | runs them. reap-stacks.sh finds   |
#   | .claude/hooks/worktree-common.sh        | worktree-fleet.sh here            |
#   | .claude/hooks/project-state.sh          | Symlinks the state file helper    |
#   | .claude/hooks/run-late-checklists.sh    | Symlinks it. It starts overdue    |
#   |                                         | checklists on SessionStart        |
#   | .claude/skills/*, commands/*         | Symlinks each one, except         |
#   |                                         | port-to-sw-agents                 |
#   | bin/ward-table.sh                       | Symlinks it into the project's    |
#   | bin/find-triage-loop.sh                 | bin/, as for bin/lint-prose.sh    |
#   | bin/check-pipeline-docs.sh              | Symlinks the pipeline doc check   |
#   | bin/check-dev-session.py                | Symlinks the room file checker    |
#   |                                         | that /dev-session runs            |
#   | tools/forgejo/vcs-*.sh                  | Symlinks each pack script and each|
#   | tools/forgejo/forgejo-*.sh              | checked git script into bin/. It  |
#   |                                         | links the old forgejo- name too.  |
#   |                                         | The libs stay in place            |
#   | .claude/check-wiring.sh                 | Copies it, and copies it again    |
#   |                                         | when the canonical file changes   |
#   | .claude/settings.json                   | Merges templates/*.settings.json  |
#   | .claude/agent-standards.stamp           | Records the submodule commit that |
#   |                                         | the last install matched          |
#
# It also links every skill directory and every slash command, except port-to-sw-agents.
# Optional pieces stay manual: the Vale lint, the task-list hook
# (bin/install-tasklist-hook.sh), and the language and framework layers.
#
# The stamp is what makes an update visible. A submodule bump moves the commit, the stamp stays
# behind, and `--check` names each file that changed between the two. Run this script again,
# then commit the bump and the stamp together.
#
# It never overwrites a file it doesn't own. A real file where a symlink belongs is reported and
# left alone. It never removes a key from settings.json, and it never duplicates one.
#
# OWN COPIES. A project may own a copy of one shared hook, bin script, skill, or command. It
# lists the path in .claude/own-copies, one entry per line: the path from the project root, then
# a reason. A line that starts with # and a blank line are ignored.
#   .claude/skills/dev-session  The room needs a custom role, see docs/room.md
# A listed path must be a real file or directory. The installer never links it and never
# overwrites it. A listed path that is a symlink or is missing, a listed path with no reason, and
# a listed path the installer doesn't manage are differences that block. A real file that the list
# doesn't name stays a difference, as before.
#
# Usage: .claude/agent-standards/bin/install.sh [--check] [target-repo-root]
# Exit:  0 when installed (or, without --check, when it made everything match)
#        1 when --check found a difference, or when a file blocks the install
#        2 when a tool is missing, or this isn't a consuming project
set -uo pipefail

# A git hook runs with GIT_DIR and its siblings set. They make every `git -C <dir>` read the
# repository that runs the hook, not <dir>. A pre-push hook then read the parent's HEAD as the
# submodule's commit and reported a false "moved" on every push from a linked worktree.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES

MODE=install
ROOT=.
for arg in "$@"; do
    case $arg in
        --check) MODE=check ;;
        -h | --help) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) ROOT=$arg ;;
    esac
done

SUB=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
ROOT=$(cd "$ROOT" 2>/dev/null && pwd -P) || { echo "install: no such directory: $ROOT" >&2; exit 2; }

command -v jq >/dev/null 2>&1 || { echo "install: jq is not installed" >&2; exit 2; }

SELF=0
if [ "$ROOT" = "$SUB" ] && [ ! -e "$ROOT/.claude/agent-standards" ]; then
    SELF=1   # this repo installing itself: the source is the root, with no submodule
elif [ "$(cd "$ROOT/.claude/agent-standards" 2>/dev/null && pwd -P)" != "$SUB" ]; then
    echo "install: $ROOT/.claude/agent-standards is not this checkout. Run it from a project that imports agent-standards there." >&2
    exit 2
fi

SETTINGS="$ROOT/.claude/settings.json"
STAMP="$ROOT/.claude/agent-standards.stamp"
# Each entry is the source path in agent-standards. The link takes the file's base name.
HOOKS=(
    hooks/vcs-guard.sh hooks/mcp-write-guard.sh hooks/check-local-credentials.sh hooks/check-workroot-branch.sh
    hooks/triage-loop-stop.sh hooks/check-green-claims.sh
    hooks/check-named-work.sh hooks/parallel-skills.sh hooks/check-start-folder.sh
    hooks/check-design-shown.sh hooks/check-red-check.sh
    bin/heal-main.sh bin/refresh-main.sh bin/reap-stacks.sh bin/headroom.sh bin/stop-stack.sh
    bin/worktree-create.sh bin/worktree-remove.sh bin/worktree-fleet.sh bin/worktree-common.sh
    bin/project-state.sh hooks/run-late-checklists.sh
)
# Scripts that a skill runs as bin/<name>. The link goes in the project's bin/.
#
# The pack scripts have a vcs- name, and the old forgejo- name stays as a link for one release
# (issue 364). The installer links both names. The checked git scripts (vcs-commit.sh,
# vcs-push.sh, vcs-branch.sh, vcs-merge.sh, vcs-rebase.sh) are new. The lib vcs-host.sh stays in
# place, as the pack lib does.
BINS=(bin/ward-table.sh bin/find-triage-loop.sh scripts/check-pipeline-docs.sh bin/check-dev-session.py
    tools/forgejo/vcs-commit.sh tools/forgejo/vcs-push.sh tools/forgejo/vcs-branch.sh
    tools/forgejo/vcs-merge.sh tools/forgejo/vcs-rebase.sh
    tools/forgejo/vcs-statuses.sh tools/forgejo/vcs-issue.sh tools/forgejo/vcs-pr.sh
    tools/forgejo/vcs-comment.sh tools/forgejo/vcs-label.sh tools/forgejo/vcs-secret.sh
    tools/forgejo/vcs-milestone.sh tools/forgejo/vcs-time.sh tools/forgejo/vcs-pr-status.sh
    tools/forgejo/vcs-pr-list.sh tools/forgejo/vcs-issue-list.sh tools/forgejo/vcs-issue-view.sh
    tools/forgejo/vcs-issue-timeline.sh tools/forgejo/vcs-ci-runs.sh tools/forgejo/vcs-ci-jobs.sh
    tools/forgejo/vcs-ci-log.sh tools/forgejo/vcs-ci-failed.sh tools/forgejo/vcs-pr-bind.sh
    tools/forgejo/vcs-stopwatch.sh tools/forgejo/vcs-protection.sh tools/forgejo/vcs-runners.sh
    tools/forgejo/vcs-issue-new.sh tools/forgejo/vcs-workflow.sh tools/forgejo/vcs-board.sh
    tools/forgejo/vcs-session.sh tools/forgejo/vcs-heal-label.sh tools/forgejo/vcs-package.sh tools/forgejo/vcs-attach.sh tools/forgejo/vcs-tick-merge.sh
    tools/forgejo/vcs-feedback.sh
    tools/forgejo/forgejo-package.sh
    tools/forgejo/forgejo-statuses.sh tools/forgejo/forgejo-issue.sh tools/forgejo/forgejo-pr.sh
    tools/forgejo/forgejo-comment.sh tools/forgejo/forgejo-label.sh tools/forgejo/forgejo-secret.sh
    tools/forgejo/forgejo-milestone.sh tools/forgejo/forgejo-time.sh tools/forgejo/forgejo-pr-status.sh
    tools/forgejo/forgejo-pr-list.sh tools/forgejo/forgejo-issue-list.sh tools/forgejo/forgejo-issue-view.sh
    tools/forgejo/forgejo-issue-timeline.sh tools/forgejo/forgejo-ci-runs.sh tools/forgejo/forgejo-ci-jobs.sh
    tools/forgejo/forgejo-ci-log.sh tools/forgejo/forgejo-ci-failed.sh tools/forgejo/forgejo-pr-bind.sh
    tools/forgejo/forgejo-stopwatch.sh tools/forgejo/forgejo-protection.sh tools/forgejo/forgejo-runners.sh
    tools/forgejo/forgejo-issue-new.sh tools/forgejo/forgejo-workflow.sh tools/forgejo/forgejo-board.sh
    tools/forgejo/forgejo-session.sh)
FRAGMENTS=(
    "$SUB/templates/vcs-guard.settings.json" "$SUB/templates/wiring.settings.json"
    "$SUB/templates/session.settings.json" "$SUB/templates/triage-loop.settings.json"
    "$SUB/templates/parallel-skills.settings.json"
)

DRIFT=()    # each entry is one difference
BLOCKED=0   # set when a difference needs a person, not the installer
drift() { DRIFT+=("$1"); }
did() { [ "$MODE" = install ] && printf 'install: %s\n' "$1"; }

# identical <path> <canonical>: succeeds when a real file or directory has the same bytes as the
# canonical one. A symlink never counts.
identical() {
    [ -L "$1" ] && return 1
    if [ -d "$2" ]; then
        [ -d "$1" ] && diff -rq "$1" "$2" >/dev/null 2>&1
    else
        [ -f "$1" ] && cmp -s "$1" "$2"
    fi
}
# real_conflict <rel> <want> <canonical>: something other than the right symlink sits at <rel>.
# A real copy with the canonical bytes is safe to replace, so install replaces it with the
# symlink. Anything else needs a person: the installer leaves it alone and names the diff.
real_conflict() {
    local rel=$1 want=$2 canon=$3 link="$ROOT/$1"
    if identical "$link" "$canon"; then
        drift "$rel is a real copy of the canonical file. The installer replaces it with a symlink to $want."
        if [ "$MODE" = install ]; then
            rm -rf "$link" && ln -s "$want" "$link" && did "replaced the copy $rel with a symlink"
        fi
    else
        drift "$rel is not a symlink to $want, and it differs from the canonical file. Replace it by hand, or list it in .claude/own-copies. The installer leaves it alone. To see the difference: diff -r $link $canon"
        BLOCKED=1
    fi
}

# --- 0. The own-copies list --------------------------------------------------
# OWN_PATHS holds each listed path. MANAGED_SEEN holds each path the loops below manage, so a
# listed path that nothing manages can be reported as a typo.
OWN_FILE="$ROOT/.claude/own-copies"
OWN_PATHS=()
MANAGED_SEEN=()
if [ -f "$OWN_FILE" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line%$'\r'}
        case $line in '' | '#'* | [[:space:]]*'#'*) continue ;; esac
        read -r opath oreason <<<"$line"
        [ -n "$opath" ] || continue
        opath=${opath#./}
        opath=${opath%/}
        OWN_PATHS+=("$opath")
        if [ -z "$oreason" ]; then
            drift ".claude/own-copies lists $opath with no reason. Add the reason after the path."
            BLOCKED=1
        fi
    done <"$OWN_FILE"
fi
# own_copy <path>: succeeds when the path is listed. It records the path as managed.
own_copy() {
    local p=$1 o
    MANAGED_SEEN+=("$p")
    for o in ${OWN_PATHS[@]+"${OWN_PATHS[@]}"}; do
        [ "$o" = "$p" ] && return 0
    done
    return 1
}
# own_copy_ok <path>: a listed path must be a real file or directory. Reports it when it is not.
own_copy_ok() {
    local p=$1
    if [ -L "$ROOT/$p" ]; then
        drift "$p is listed in .claude/own-copies but is a symlink. Replace it with a real copy, or take it off the list."
        BLOCKED=1
    elif [ ! -e "$ROOT/$p" ]; then
        drift "$p is listed in .claude/own-copies but does not exist. Add the copy, or take it off the list."
        BLOCKED=1
    fi
}

# --- 1. Hook symlinks ------------------------------------------------------
for entry in "${HOOKS[@]}"; do
    h=${entry##*/}
    link="$ROOT/.claude/hooks/$h"
    want="../agent-standards/$entry"
    [ "$SELF" -eq 1 ] && want="../../$entry"
    if own_copy ".claude/hooks/$h"; then
        own_copy_ok ".claude/hooks/$h"
        continue
    fi
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$want" ]; then
        continue
    elif [ -e "$link" ] || [ -L "$link" ]; then
        real_conflict ".claude/hooks/$h" "$want" "$SUB/$entry"
    else
        drift ".claude/hooks/$h is missing"
        if [ "$MODE" = install ]; then
            mkdir -p "$ROOT/.claude/hooks" && ln -s "$want" "$link" && did "linked .claude/hooks/$h"
        fi
    fi
done

# --- 1b. Bin symlinks -------------------------------------------------------
# This repo already holds the real file at bin/, so it needs no link when it installs itself.
if [ "$SELF" -eq 0 ]; then
    for entry in "${BINS[@]}"; do
        b=${entry##*/}
        link="$ROOT/bin/$b"
        want="../.claude/agent-standards/$entry"
        if own_copy "bin/$b"; then
            own_copy_ok "bin/$b"
            continue
        fi
        if [ -L "$link" ] && [ "$(readlink "$link")" = "$want" ]; then
            continue
        elif [ -e "$link" ] || [ -L "$link" ]; then
            real_conflict "bin/$b" "$want" "$SUB/$entry"
        else
            drift "bin/$b is missing"
            if [ "$MODE" = install ]; then
                mkdir -p "$ROOT/bin" && ln -s "$want" "$link" && did "linked bin/$b"
            fi
        fi
    done
fi

# --- 1c. Skill and command symlinks -----------------------------------------
# Every skill directory and every command file links in, except port-to-sw-agents. That skill
# stays in this repo. This repo links its own skills and commands by hand, so it skips this step.
if [ "$SELF" -eq 0 ]; then
    for kind in skills commands; do
        for src in "$SUB/$kind"/*; do
            [ -e "$src" ] || continue
            n=${src##*/}
            [ "$n" = port-to-sw-agents ] && continue
            link="$ROOT/.claude/$kind/$n"
            want="../agent-standards/$kind/$n"
            if own_copy ".claude/$kind/$n"; then
                own_copy_ok ".claude/$kind/$n"
                continue
            fi
            if [ -L "$link" ] && [ "$(readlink "$link")" = "$want" ]; then
                continue
            elif [ -e "$link" ] || [ -L "$link" ]; then
                real_conflict ".claude/$kind/$n" "$want" "$SUB/$kind/$n"
            else
                drift ".claude/$kind/$n is missing"
                if [ "$MODE" = install ]; then
                    mkdir -p "$ROOT/.claude/$kind" && ln -s "$want" "$link" && did "linked .claude/$kind/$n"
                fi
            fi
        done
    done
fi

# A listed path that no loop manages is a typo, or a path that the installer never links.
for o in ${OWN_PATHS[@]+"${OWN_PATHS[@]}"}; do
    seen=0
    for m in ${MANAGED_SEEN[@]+"${MANAGED_SEEN[@]}"}; do
        [ "$m" = "$o" ] && { seen=1; break; }
    done
    if [ "$seen" -eq 0 ]; then
        drift ".claude/own-copies lists $o, which the installer does not link. Check the path."
        BLOCKED=1
    fi
done

# --- 2. The copy of check-wiring.sh ---------------------------------------
src="$SUB/hooks/check-wiring.sh"
dst="$ROOT/.claude/check-wiring.sh"
if [ ! -f "$dst" ]; then
    drift ".claude/check-wiring.sh is missing"
elif ! cmp -s "$src" "$dst"; then
    drift ".claude/check-wiring.sh is a stale copy of hooks/check-wiring.sh"
fi
if [ "$MODE" = install ] && { [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; }; then
    mkdir -p "$ROOT/.claude" && cp "$src" "$dst" && chmod +x "$dst" && did "copied hooks/check-wiring.sh to .claude/check-wiring.sh"
fi

# --- 2b. The restamp workflow ---------------------------------------------
# A pin bump leaves the stamp, and sometimes the copied check-wiring.sh, behind. The workflow
# runs this installer on the bump PR and commits the result, so no one opens a wiring fix PR.
# A project with no .github/workflows has no CI to heal, and this repo has no pin to bump.
wsrc="$SUB/templates/workflows/restamp-agent-standards.yml"
wdst="$ROOT/.github/workflows/restamp-agent-standards.yml"
if [ "$SELF" -eq 0 ] && [ -d "$ROOT/.github/workflows" ] && [ -f "$wsrc" ]; then
    if [ ! -f "$wdst" ]; then
        drift ".github/workflows/restamp-agent-standards.yml is missing, so a pin bump needs a hand-made wiring fix PR"
    elif ! cmp -s "$wsrc" "$wdst"; then
        drift ".github/workflows/restamp-agent-standards.yml is a stale copy of templates/workflows/restamp-agent-standards.yml"
    fi
    if [ "$MODE" = install ] && { [ ! -f "$wdst" ] || ! cmp -s "$wsrc" "$wdst"; }; then
        cp "$wsrc" "$wdst" && did "copied templates/workflows/restamp-agent-standards.yml to .github/workflows/"
    fi

    # --- 2c. The wiring check in CI ---
    # Some workflow of the project must check out the submodule (`submodules: true`) and run
    # `check-wiring.sh --ci`. A project with only the restamp workflow has no CI of its own. It
    # needs neither. When a workflow exists and none runs the check, the installer copies the
    # wiring template. consumers-sweep.sh tests the same two strings through the API.
    other=0 has_sub=0 has_step=0
    for wf in "$ROOT"/.github/workflows/*.yml "$ROOT"/.github/workflows/*.yaml; do
        [ -f "$wf" ] || continue
        [ "$(basename "$wf")" = restamp-agent-standards.yml ] && continue
        other=1
        grep -Eq 'submodules:[[:space:]]*(true|recursive)' "$wf" && has_sub=1
        grep -q 'check-wiring\.sh --ci' "$wf" && has_step=1
    done
    gsrc="$SUB/templates/workflows/check-agent-standards-wiring.yml"
    gdst="$ROOT/.github/workflows/check-agent-standards-wiring.yml"
    if [ "$other" -eq 1 ] && [ -f "$gsrc" ]; then
        if [ -f "$gdst" ] && ! cmp -s "$gsrc" "$gdst"; then
            drift ".github/workflows/check-agent-standards-wiring.yml is a stale copy of templates/workflows/check-agent-standards-wiring.yml"
            [ "$MODE" = install ] && cp "$gsrc" "$gdst" && did "refreshed .github/workflows/check-agent-standards-wiring.yml"
        elif [ ! -f "$gdst" ] && { [ "$has_sub" -eq 0 ] || [ "$has_step" -eq 0 ]; }; then
            drift "no workflow checks out the submodule with submodules: true and runs check-wiring.sh --ci, so a stale stamp passes CI"
            [ "$MODE" = install ] && cp "$gsrc" "$gdst" && did "copied templates/workflows/check-agent-standards-wiring.yml to .github/workflows/"
        fi
    fi
fi

# --- 3. Merge the settings fragments --------------------------------------
# Adds each hook block and each deny entry that the target lacks. It merges no allow list, and it
# never removes an allow entry that the project has. Compares whole blocks, so a
# block that the project changed by hand gets an added copy of the canonical one.
# shellcheck disable=SC2016  # the $ names are jq variables, not shell ones
MERGE='
  . as $t
  | (if (.hooks.SessionStart // null) == null then .
     else .hooks.SessionStart |= map(select(any(.hooks[]?; .command == "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/run-late-checklists.sh") | not))
     end)
  | . as $t
  | reduce (($f[0].hooks // {}) | to_entries[]) as $e ($t;
      .hooks[$e.key] = ((.hooks[$e.key] // []) as $have
        | $have + [$e.value[] | . as $b
            | select(($have | any(.matcher == $b.matcher and .hooks == $b.hooks)) | not)]))
  | if ($f[0].permissions.deny // []) == [] then .
    else .permissions.deny = ((.permissions.deny // []) as $have
        | $have + [$f[0].permissions.deny[] | . as $x | select(($have | index($x)) | not)])
    end
  | ($f[0].env // {}) as $env | .env = ((.env // {}) + $env) | if .env == {} then del(.env) else . end
'

current='{}'
[ -f "$SETTINGS" ] && current=$(cat "$SETTINGS")
if ! printf '%s' "$current" | jq -e 'type == "object"' >/dev/null 2>&1; then
    drift ".claude/settings.json is not a JSON object. Fix it by hand."
    BLOCKED=1
else
    merged=$current
    for frag in "${FRAGMENTS[@]}"; do
        merged=$(printf '%s' "$merged" | jq --slurpfile f "$frag" "$MERGE") || { echo "install: cannot merge $frag" >&2; exit 2; }
    done
    if ! jq -en --argjson a "$current" --argjson b "$merged" '$a == $b' >/dev/null; then
        drift ".claude/settings.json lacks entries from templates/*.settings.json"
        if [ "$MODE" = install ]; then
            mkdir -p "$ROOT/.claude" && printf '%s\n' "$merged" | jq . >"$SETTINGS" && did "merged the settings fragments into .claude/settings.json"
        fi
    fi
fi

# --- 4. The stamp ---------------------------------------------------------
sha=""
[ "$SELF" -eq 0 ] && sha=$(git -C "$SUB" rev-parse HEAD 2>/dev/null || true)
if [ -n "$sha" ]; then
    old=""
    [ -f "$STAMP" ] && old=$(tr -d '[:space:]' <"$STAMP")
    if [ -z "$old" ]; then
        drift ".claude/agent-standards.stamp is missing, so nobody has recorded which agent-standards commit this project matches"
    elif [ "$old" != "$sha" ]; then
        msg="agent-standards moved from ${old:0:9} to ${sha:0:9} since the last install."
        if git -C "$SUB" cat-file -e "$old^{commit}" 2>/dev/null; then
            changed=$(git -C "$SUB" diff --name-status "$old" "$sha" -- . ':!docs' 2>/dev/null)
            count=$(printf '%s\n' "$changed" | grep -c .)
            msg="$msg Changed files (A added, M changed, D removed):
$(printf '%s\n' "$changed" | head -40 | sed 's/^/    /')"
            [ "$count" -gt 40 ] && msg="$msg
    ... and $((count - 40)) more"
        else
            msg="$msg The old commit is not in the submodule, so the change list is not available."
        fi
        drift "$msg"
    fi
    if [ "$MODE" = install ] && [ "$BLOCKED" -eq 0 ] && [ "$old" != "$sha" ]; then
        printf '%s\n' "$sha" >"$STAMP" && did "wrote .claude/agent-standards.stamp (${sha:0:9})"
    fi
fi

# --- Report ---------------------------------------------------------------
if [ "$MODE" = check ]; then
    [ "${#DRIFT[@]}" -eq 0 ] && exit 0
    printf 'The agent-standards install differs from the canonical one:\n'
    printf '  - %s\n' "${DRIFT[@]}"
    printf 'Fix: .claude/agent-standards/bin/install.sh, then commit .claude/.\n'
    exit 1
fi

if [ "$BLOCKED" -ne 0 ]; then
    printf 'install: a file blocks the install:\n'
    printf '  - %s\n' "${DRIFT[@]}"
    exit 1
fi
[ "${#DRIFT[@]}" -eq 0 ] && echo "install: already up to date"
# A hook that is missing or cannot start lets a lint or test failure reach CI. Warn, never fail:
# installing a git hook is the user's choice.
if [ -x "$SUB/bin/check-git-hooks.sh" ] && { [ "$SELF" -eq 1 ] || [ -f "$ROOT/hk.pkl" ] || [ -d "$ROOT/git-hooks" ]; }; then
    "$SUB/bin/check-git-hooks.sh" --dir "$ROOT" 2>/dev/null | sed 's/^/install: /' || true
fi
echo "install: done. Commit .claude/ (the stamp, settings.json, check-wiring.sh) with the submodule bump."
exit 0
