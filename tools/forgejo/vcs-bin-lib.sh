#!/usr/bin/env bash
# Shared helper for the scripts that hand their whole job to the `vcs` binary. Source it. See
# docs/Topics/Forgejo-Scripts.md.
#
# vcs_exec <script-name> <noun> <verb> [argument]...
#   Runs `vcs <noun> <verb> <argument>...` in place of the script. $VCS_BIN names the binary when it
#   is not on the PATH. The binary reads $VCS_TOKEN, then the tea login of the host. Without the
#   binary, the script exits 69.
#
# vcs_join_labels [argument]...
#   Sets the array VCS_ARGS to the arguments, with each repeated `--label <name>` folded into one
#   `--label <name>,<name>`. The old scripts took a repeated flag. The binary takes a list.

vcs_exec() {
  local script="$1" noun="$2" verb="$3"
  shift 3
  vcs_prepare "$script" "$noun" "$verb"
  exec "$VCS_BINARY" "$noun" "$verb" "$@"
}

# vcs_deprecated <script-name> [noun [verb]]
#   Prints one line on stderr: the script is DEPRECATED, and the `vcs` command to run in its place.
#   The script goes away after 2026-12-29. It prints nothing when $VCS_NO_DEPRECATION_WARNING is 1.
#   It prints at most once in a process. A noun or a verb that is empty, or that starts with `-`,
#   is left out of the command. Output on stdout and the exit code never change.
vcs_deprecated() {
  local script="$1" noun="${2:-}" verb="${3:-}" cmd="vcs"
  [ "${VCS_NO_DEPRECATION_WARNING:-}" = 1 ] && return 0
  [ -z "${VCS_DEPRECATION_SHOWN:-}" ] || return 0
  VCS_DEPRECATION_SHOWN=1
  case "$noun" in "" | -*) noun="" ;; esac
  case "$verb" in "" | -* | [0-9]*) verb="" ;; esac
  if [ -n "$noun" ]; then
    cmd="$cmd $noun"
    [ -z "$verb" ] || cmd="$cmd $verb"
  else
    cmd="vcs <noun> <verb>"
  fi
  echo "$script: DEPRECATED. Run \`$cmd\` instead. The script goes away after 2026-12-29." >&2
}

# vcs_prepare <script-name> [noun [verb]]
#   Sets $VCS_BINARY to the binary, or exits 69 when it is missing. It also maps the old
#   $FORGEJO_TRACE to $VCS_TRACE, and prints the deprecation line with vcs_deprecated. A script
#   that must change the output of the binary calls this, then runs "$VCS_BINARY" itself. A script
#   that passes the output through uses vcs_exec.
vcs_prepare() {
  local script="$1" bin
  vcs_deprecated "$script" "${2:-}" "${3:-}"
  bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
  if [ -z "$bin" ] || [ ! -x "$bin" ]; then
    echo "$script: the vcs binary is missing. Install it from the releases of packages/vcs, or set VCS_BIN." >&2
    exit 69
  fi
  VCS_BINARY="$bin"
  # The old scripts took the trace from $FORGEJO_TRACE. The binary reads $VCS_TRACE.
  if [ -z "${VCS_TRACE:-}" ] && [ -n "${FORGEJO_TRACE:-}" ]; then
    export VCS_TRACE="$FORGEJO_TRACE"
  fi
}

# vcs_run_ok <noun> <verb> [argument]...
#   Runs the binary after vcs_prepare, drops its line of output, and prints `ok` when it
#   succeeds. The old scripts printed `ok` for a write with no row of output. The messages and the
#   hints of the binary stay on stderr. A failure exits with the exit code of the binary.
vcs_run_ok() {
  local rc=0
  "$VCS_BINARY" "$@" >/dev/null || rc=$?
  [ "$rc" -eq 0 ] || exit "$rc"
  echo ok
}

vcs_join_labels() {
  local labels="" arg
  VCS_ARGS=()
  while [ $# -gt 0 ]; do
    arg="$1"
    if [ "$arg" = "--label" ] && [ $# -ge 2 ]; then
      labels="${labels:+$labels,}$2"
      shift 2
      continue
    fi
    VCS_ARGS+=("$arg")
    shift
  done
  if [ -n "$labels" ]; then
    VCS_ARGS+=(--label "$labels")
  fi
}
