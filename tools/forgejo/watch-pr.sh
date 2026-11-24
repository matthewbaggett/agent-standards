#!/usr/bin/env bash
# Canonical copy: agent-standards/tools/forgejo/watch-pr.sh. Symlink it into a consuming project
# as `bin/watch-pr.sh`. See agent-standards/docs/Topics/VCS.md, section "Watch it with the
# script".
#
# Watch a Forgejo pull request until its CI and its merge state both settle.
#
# Why: the desktop app's Auto-fix reads a pull request through `gh`. It can't bind a Forgejo
# pull request. So nothing wakes the session when a check goes red or when main moves. This
# script does that job. Run it in the background, or under Monitor, right after
# `tea pulls create`.
#
# The script runs `vcs pr watch` of the vcs binary with the same arguments. The binary reads the
# live head on each poll, prints one line each time the state changes, and prints one RESULT line
# at the end. It checks for a conflict with `git merge-tree`, counts a required check with no
# status as pending, and writes `watch-pr-<index>.pid` in the git common dir. A second watcher of
# the same index refuses to start. `--status` tells a live watcher from a dead one. The script
# prints no `forgejo: tool=` line.
#
# Usage: watch-pr.sh <index> [--repo owner/name] [--remote name] [--interval seconds] [--timeout seconds]
#        watch-pr.sh <index> --status    (exit 0 = a watcher is alive, exit 1 = none is)
# Exit 0  = every check passed, every required check is present, and no conflict.
# Exit 1  = a check failed, or a read failed.
# Exit 2  = the pull request conflicts with its base branch.
# Exit 3  = the pull request is closed or merged.
# Exit 4  = the timeout came first.
# Exit 5  = another watcher of this index is alive.
# Exit 64 = usage error.
# Exit 69 = the vcs binary is missing, or it has no usable driver.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=tools/forgejo/vcs-bin-lib.sh
. "$here/vcs-bin-lib.sh"

vcs_exec "watch-pr.sh" pr watch "$@"
