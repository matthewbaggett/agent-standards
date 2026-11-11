#!/usr/bin/env bash
# Run ONE heavy command at a time across all sessions on a small machine (it also helps on a big one).
#
# On 2026-11-11 WindowServer crashed (SIGBUS while its own code pages were swapped
# out) under memory and disk pressure from several sessions building at once.
# Wrap anything heavy in this script so jobs queue instead of piling up:
#
#   heavy-job.sh cargo clippy --all-targets --locked
#   heavy-job.sh "$CARGO_TARGET_DIR/release/<binary>" <args>
#
# Heavy means: cargo build/check/clippy/test, any fl-viewer render or --bench,
# Ghidra/Java, large git or LFS operations. It runs the command at low priority
# (nice 10) with CARGO_BUILD_JOBS=2 and CARGO_INCREMENTAL=0 (incremental mode
# writes far more to disk), and releases the lock when the command ends or dies.
# Waits up to HEAVY_WAIT_MAX seconds (default 1800), then exits 75.
#
# The lock is a directory holding two files (pid, cmd). It is released by
# deleting those two files and then `rmdir`, which can only remove an empty
# directory: there is deliberately no recursive delete anywhere in this script.
#
# Keep a copy at a stable path outside the repos: <workspace>/heavy-job.sh, where
# <workspace> is the `workspace` of .claude/dev-session.yaml. The
# /dev-session skill copies it there. Every worktree and every sibling repo then uses one lock.
set -u
[ "$#" -ge 1 ] || { echo "usage: $0 <command> [args...]" >&2; exit 64; }

# One shared build folder for every checkout and worktree of a Rust project. A separate
# target folder per worktree held tens of thousands of files each and helped fill the
# kernel's file table. The folder is named after the repo that owns the worktree, so every
# worktree of one repo shares it. Binaries land in $CARGO_TARGET_DIR/release/, not in
# ./target/. Set CARGO_TARGET_DIR yourself to override it.
if [ -z "${CARGO_TARGET_DIR:-}" ]; then
  top=$(git rev-parse --show-toplevel 2>/dev/null || true)
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
  if [ -n "$top" ] && [ -n "$common" ] && [ -f "$top/Cargo.toml" ]; then
    CARGO_TARGET_DIR="$HOME/.cache/cargo-targets/$(basename "$(dirname "$common")")"
    mkdir -p "$CARGO_TARGET_DIR"
    # macOS only: keep Spotlight out of the build folder.
    [ "$(uname -s)" = Darwin ] && : > "$(dirname "$CARGO_TARGET_DIR")/.metadata_never_index"
    export CARGO_TARGET_DIR
  fi
fi

LOCK="${HEAVY_LOCK:-/tmp/claude-$(id -u)/heavy-job.lock}"
WAIT_MAX="${HEAVY_WAIT_MAX:-1800}"
mkdir -p "$(dirname "$LOCK")"

release() {
  rm -f "$LOCK/pid" "$LOCK/cmd"
  rmdir "$LOCK" 2>/dev/null || true
}

waited=0
while ! mkdir "$LOCK" 2>/dev/null; do
  holder=$(cat "$LOCK/pid" 2>/dev/null || true)
  # A holder that no longer exists left a stale lock: clear it and retry.
  if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
    release
    continue
  fi
  if [ "$waited" -ge "$WAIT_MAX" ]; then
    echo "heavy-job: gave up after ${waited}s waiting for: $(cat "$LOCK/cmd" 2>/dev/null)" >&2
    exit 75
  fi
  if [ $((waited % 60)) -eq 0 ]; then
    echo "heavy-job: queued behind pid ${holder:-?}: $(cat "$LOCK/cmd" 2>/dev/null)" >&2
  fi
  perl -e 'select(undef,undef,undef,5)'
  waited=$((waited + 5))
done

echo $$ > "$LOCK/pid"
printf '%s\n' "$*" > "$LOCK/cmd"
trap release EXIT
trap 'exit 130' INT TERM HUP

nice -n 10 env CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}" CARGO_INCREMENTAL=0 "$@"
rc=$?
exit "$rc"
