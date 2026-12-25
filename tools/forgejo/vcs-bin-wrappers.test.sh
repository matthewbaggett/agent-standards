#!/usr/bin/env bash
# Test table for the deprecation line of the scripts that stay: vcs-attach.sh, vcs-board.sh,
# vcs-session.sh, vcs-heal-label.sh, vcs-tick-merge.sh, and vcs-feedback.sh. Each prints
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
dep vcs-feedback.sh "vcs pr feedback list" list --pr 7
dep vcs-feedback.sh "vcs pr feedback seen" seen

VCS_NO_DEPRECATION_WARNING=1 ft_run "feedback passes its arguments on" vcs-feedback.sh list --pr 7 --pr 8 --new
ft_eq "feedback call" "$FT_OUT" "stub: pr feedback list --pr 7 --pr 8 --new"
STUB_EXIT=1 VCS_NO_DEPRECATION_WARNING=1 ft_run "feedback keeps the exit code" vcs-feedback.sh list
ft_eq "feedback exit" "$FT_RC" 1

cat >"$FT_WORK/env-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $* login=${FORGEJO_TEA_LOGIN:-}"
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$FT_WORK/env-stub"
export VCS_BIN="$FT_WORK/env-stub"
VCS_NO_DEPRECATION_WARNING=1 ft_run "attach passes its arguments on" vcs-attach.sh 7 a.png --comment
ft_eq "attach call" "$FT_OUT" "stub: attach --host git.grey.ooo 7 a.png --comment login=forgejo-mcp"
VCS_NO_DEPRECATION_WARNING=1 FORGEJO_TEA_LOGIN=me ft_run "attach keeps a named login" vcs-attach.sh 7 a.png
ft_eq "attach named login" "$FT_OUT" "stub: attach --host git.grey.ooo 7 a.png login=me"
STUB_EXIT=65 VCS_NO_DEPRECATION_WARNING=1 ft_run "attach keeps the exit code" vcs-attach.sh 7 a.png
ft_eq "attach exit" "$FT_RC" 65

# A script that needs the binary exits 69 when it is missing, and names the fix.
export VCS_BIN="$FT_WORK/missing"
VCS_NO_DEPRECATION_WARNING=1 ft_run "missing binary" vcs-tick-merge.sh --dry-run
ft_eq "missing binary exit 69" "$FT_RC" 69
ft_has "missing binary names the fix" "$FT_ERR" "the vcs binary is missing"

ft_summary
