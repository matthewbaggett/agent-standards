#!/usr/bin/env bash
# Test table for the deprecation line of the scripts that stay while `vcs` has no verb for them:
# vcs-attach.sh, vcs-board.sh, vcs-session.sh, vcs-heal-label.sh, and vcs-tick-merge.sh. Each prints
# one DEPRECATED line on stderr, once. VCS_NO_DEPRECATION_WARNING=1 silences it. The other wrapper
# scripts are gone. Run `vcs <noun> <verb>` for them.
#
# Usage: tools/forgejo/vcs-bin-wrappers.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/vcs-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/vcs-test-lib.sh"
ft_init
ft_tools

cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub"

dep() { # <script> <replacement> <argument>...
  local script="$1" want="$2"
  shift 2
  VCS_NO_DEPRECATION_WARNING=0 ft_run "$script warns" "$script" "$@"
  ft_has "$script warning line" "$FT_ERR" "$script: DEPRECATED. Run \`$want\` instead. The script goes away after 2026-12-29."
  ft_eq "$script warns once" "$(grep -c DEPRECATED <<<"$FT_ERR")" 1
  local rc="$FT_RC" out="$FT_OUT"
  VCS_NO_DEPRECATION_WARNING=1 ft_run "$script is silenced" "$script" "$@"
  ft_lacks "$script silent when asked" "$FT_ERR" "DEPRECATED"
  ft_eq "$script stdout same with and without" "$FT_OUT" "$out"
  ft_eq "$script exit code same with and without" "$FT_RC" "$rc"
}

dep vcs-attach.sh "vcs attach" --help
dep vcs-board.sh "vcs board" --help
dep vcs-session.sh "vcs session" --help
dep vcs-heal-label.sh "vcs pr heal" 7
dep vcs-tick-merge.sh "vcs pr tick" --dry-run

# A script that needs the binary exits 69 when it is missing, and names the fix.
export VCS_BIN="$FT_WORK/missing"
VCS_NO_DEPRECATION_WARNING=1 ft_run "missing binary" vcs-tick-merge.sh --dry-run
ft_eq "missing binary exit 69" "$FT_RC" 69
ft_has "missing binary names the fix" "$FT_ERR" "the vcs binary is missing"

ft_summary
