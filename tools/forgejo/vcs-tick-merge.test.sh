#!/usr/bin/env bash
# Test table for tools/forgejo/vcs-tick-merge.sh. The script hands the call to `vcs pr tick`, so a stub
# stands in for the binary. The binary has its own Go tests.
#
# Usage: tools/forgejo/vcs-tick-merge.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools

S=vcs-tick-merge.sh

cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub"

ft_run "the binary gets the call" "$S" --dry-run --repo o/r
ft_eq "exit 0" "$FT_RC" 0
ft_has "arguments pass through" "$FT_OUT" "stub: pr tick --dry-run --repo o/r"

STUB_EXIT=3 ft_run "the exit code of the binary passes through" "$S" --dry-run --repo o/r
ft_eq "exit 3" "$FT_RC" 3

export VCS_BIN="$FT_WORK/missing"
ft_run "a binary that does not exist" "$S" --dry-run --repo o/r
ft_eq "exit 69" "$FT_RC" 69
ft_has "the message names the binary" "$FT_ERR" "the vcs binary is missing"

ft_summary
