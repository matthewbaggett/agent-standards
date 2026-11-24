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
  local script="$1" noun="$2" verb="$3" bin
  shift 3
  bin="${VCS_BIN:-$(command -v vcs 2>/dev/null || true)}"
  if [ -z "$bin" ] || [ ! -x "$bin" ]; then
    echo "$script: the vcs binary is missing. Install it from the releases of packages/vcs, or set VCS_BIN." >&2
    exit 69
  fi
  # The old scripts took the trace from $FORGEJO_TRACE. The binary reads $VCS_TRACE.
  if [ -z "${VCS_TRACE:-}" ] && [ -n "${FORGEJO_TRACE:-}" ]; then
    export VCS_TRACE="$FORGEJO_TRACE"
  fi
  exec "$bin" "$noun" "$verb" "$@"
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
