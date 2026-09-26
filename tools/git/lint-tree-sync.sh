#!/usr/bin/env bash
#
# Tree-sync guard: the working tree agrees with the index about submodules and symlinks.
#
# Canonical copy: agent-standards/tools/git/lint-tree-sync.sh. A consuming project symlinks
# it into its own `bin/` and runs it from its git hooks and its CI Lint job. See README.md's
# "Tree-sync check" section for the wiring, including the guard the hook step needs.
#
# ---------------------------------------------------------------------------
# The failure this prevents
# ---------------------------------------------------------------------------
#
# On 2026-09-23, in Grey.ooo/Someones.Computer, finishing a `git merge origin/main` staged a
# newer `.claude/agent-standards` gitlink while the submodule's checkout stayed at the old
# commit. The pre-commit hook's prose step then died with
#
#     Could not open input file: bin/lint-prose-quality.php
#
# `bin/lint-prose-quality.php` is a tracked symlink into this submodule, and the old commit
# did not contain its target. Nothing named the real cause. Whichever step first opened a
# dangling path took the blame, and the `.claude/{commands,skills,hooks}` symlinks into the
# same submodule dangle just as quietly. `git submodule update --init .claude/agent-standards`
# fixed it. This script turns that state into a failure that names the fix.
#
# hooks/check-wiring.sh overlaps with check 2 below, but it runs at session start, only looks
# under `.claude/`, and never compares a submodule's checkout with the index. This runs at
# commit time, over every tracked symlink.
#
# ---------------------------------------------------------------------------
# Two checks
# ---------------------------------------------------------------------------
#
#   1. Every submodule's checked-out HEAD equals the gitlink in the index. This is the
#      `+` row of `git submodule status`, read straight from `git ls-files -s` instead so
#      it costs one `rev-parse` per submodule and no `describe`. An intentional staged pin
#      bump passes, because after `git add <path>` the index and the checkout agree. An
#      uninitialised submodule (the `-` row) fails too, unless TREE_SYNC_ALLOW_UNINITIALISED=1.
#      A gitlink in conflict (the `U` row, stages 1 to 3) fails with its own message.
#      Nested submodules are not walked.
#   2. Every tracked symlink (mode 120000) resolves to something that exists. Each dangling
#      link is named with its target. When the target lies inside a submodule, the fix from
#      check 1 is named too.
#
# TREE_SYNC_ALLOW_UNINITIALISED=1 is for a CI job that checks out only the submodules it
# needs. It turns the `-` rows into notes. It never relaxes the `+` rows or check 2, so a
# symlink into a submodule the job skipped still fails.
#
# Git plumbing, a string compare per path, no network, no Docker. Sub-second, which is why a
# consuming project can run it on every commit with no file glob.

set -euo pipefail

fail=0
note() { printf '%s\n' "$*" >&2; }

root=$(git rev-parse --show-toplevel 2>/dev/null || true)
if [ -z "$root" ]; then
    note "lint-tree-sync: not inside a git working tree — nothing to check."
    exit 0
fi
cd "$root"

allow_uninit="${TREE_SYNC_ALLOW_UNINITIALISED:-0}"

# A git hook runs with GIT_DIR (and, for some commits, GIT_INDEX_FILE) exported. They are
# right for the superproject reads below, but `git -C <submodule>` inherits them too and
# then answers for the SUPERPROJECT: every submodule reported the parent's HEAD, and the
# first pre-commit run of this script failed on all ten submodules of a clean tree. So
# each call into a submodule clears them first, the same way git-submodule.sh does.
local_env_vars=$(git rev-parse --local-env-vars)
submodule_head() {
    (
        # Word splitting is the point: one variable name per word.
        # shellcheck disable=SC2086
        unset $local_env_vars
        git -C "$1" rev-parse -q --verify HEAD 2>/dev/null
    ) || true
}

# Lexically normalise a relative path: drop `.` and empty segments, fold `x/..`. Pure string
# work, so a target that does not exist can still be placed inside or outside a submodule.
normalise() {
    local rest="$1" out="" seg
    while [ -n "$rest" ]; do
        case "$rest" in
            */*) seg=${rest%%/*}; rest=${rest#*/} ;;
            *) seg=$rest; rest="" ;;
        esac
        case "$seg" in
            "" | .) ;;
            ..)
                case "$out" in
                    "" | .. | */..) out=${out:+$out/}.. ;;
                    */*) out=${out%/*} ;;
                    *) out="" ;;
                esac
                ;;
            *) out=${out:+$out/}$seg ;;
        esac
    done
    printf '%s\n' "$out"
}

# --- one pass over the index ------------------------------------------------
# A tree of a few thousand files makes the per-entry cost matter, so the mode prefix is
# matched before anything else is expanded. Gitlinks are checked in this pass. Symlinks
# are collected for check 2, which needs the full submodule list first.
# Newline-separated lists: every gitlink path, every stage-0 symlink path, and every
# gitlink whose checkout is not the pinned commit (so check 2 can say which fix applies).
submodules=""
symlinks=""
drifted=""
conflicted=""
uninit_notes=""

while IFS= read -r -d '' entry; do
    case "$entry" in
        "120000 "*)
            case "$entry" in
                *" 0"$'\t'*) symlinks="${symlinks:+$symlinks$'\n'}${entry#*$'\t'}" ;;
            esac
            continue
            ;;
        "160000 "*) ;;
        *) continue ;;
    esac

    # --- check 1: submodule checkouts match the index -----------------------
    meta=${entry%%$'\t'*}
    path=${entry#*$'\t'}
    rest=${meta#* }
    sha=${rest%% *}
    stage=${rest#* }

    if [ "$stage" != "0" ]; then
        case $'\n'"$conflicted"$'\n' in
            *$'\n'"$path"$'\n'*) continue ;;
        esac
        conflicted="${conflicted:+$conflicted$'\n'}$path"
        submodules="${submodules:+$submodules$'\n'}$path"
        drifted="${drifted:+$drifted$'\n'}$path"
        fail=1
        note "FAIL: submodule $path has a gitlink conflict (a merge left it unresolved)."
        note "  Decide which commit ships, then stage it — VCS.md's \"Submodule pins go"
        note "  backwards silently\" has the ancestry check:"
        note ""
        note "      git -C $path merge-base --is-ancestor <old> <new>"
        note "      git -C $path checkout <descendant> && git add $path"
        note ""
        continue
    fi

    submodules="${submodules:+$submodules$'\n'}$path"

    if [ ! -e "$path/.git" ]; then
        drifted="${drifted:+$drifted$'\n'}$path"
        if [ "$allow_uninit" = "1" ]; then
            uninit_notes="${uninit_notes:+$uninit_notes$'\n'}$path"
            continue
        fi
        fail=1
        note "FAIL: submodule $path is not initialised (index pins ${sha:0:12})."
        note "  Fix:"
        note ""
        note "      git submodule update --init $path"
        note ""
        continue
    fi

    head=$(submodule_head "$path")
    if [ "$head" != "$sha" ]; then
        drifted="${drifted:+$drifted$'\n'}$path"
        fail=1
        note "FAIL: submodule $path is checked out at ${head:0:12}, but the index pins ${sha:0:12}."
        note "  Any tracked symlink into it now reads the wrong commit. To match the index:"
        note ""
        note "      git submodule update --init $path"
        note ""
        note "  Or, if the checkout is the pin you mean to ship, stage it:"
        note ""
        note "      git add $path"
        note ""
    fi
done < <(git ls-files -s -z)

# --- check 2: every tracked symlink resolves --------------------------------
while IFS= read -r path; do
    [ -n "$path" ] || continue

    # Deleted from the working tree, or replaced by a regular file: git status reports that
    # already, and it is not a link that dangles.
    [ -L "$path" ] || continue
    [ -e "$path" ] && continue

    fail=1
    target=$(readlink "$path")
    note "FAIL: symlink $path dangles."
    note "    -> $target"

    case "$target" in
        /*)
            case "$target" in
                "$root"/*) resolved=${target#"$root"/} ;;
                *) resolved="" ;;
            esac
            ;;
        *)
            case "$path" in
                */*) resolved=$(normalise "${path%/*}/$target") ;;
                *) resolved=$(normalise "$target") ;;
            esac
            ;;
    esac

    owner=""
    if [ -n "$resolved" ] && [ -n "$submodules" ]; then
        while IFS= read -r sub; do
            case "$resolved/" in
                "$sub"/*) owner=$sub; break ;;
            esac
        done <<<"$submodules"
    fi

    if [ -n "$owner" ]; then
        case $'\n'"$drifted"$'\n' in
            *$'\n'"$owner"$'\n'*)
                note "  The target is inside submodule $owner, which is not at its pinned commit."
                note "  Bring its checkout to the pin:"
                note ""
                note "      git submodule update --init $owner"
                ;;
            *)
                note "  The target is inside submodule $owner, which IS at its pinned commit."
                note "  That commit does not contain the target. Bump the pin, or repoint the link."
                ;;
        esac
    else
        note "  The target is not inside a submodule. Restore it, or repoint or remove the link."
    fi
    note ""
done <<<"$symlinks"

if [ -n "$uninit_notes" ]; then
    printf 'Not initialised here, allowed by TREE_SYNC_ALLOW_UNINITIALISED=1:\n'
    while IFS= read -r sub; do printf '    %s\n' "$sub"; done <<<"$uninit_notes"
fi

if [ "$fail" -ne 0 ]; then
    exit 1
fi

printf 'Every submodule checkout matches the index, and every tracked symlink resolves.\n'
