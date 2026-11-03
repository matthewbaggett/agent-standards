#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-workflow.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh. The stubs answer the dispatch route, so no live workflow starts.
#
# Usage: tools/forgejo/forgejo-workflow.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-workflow.sh

log() { cat "$FT_WORK/calls.log"; }

ft_tools fj tea curl
ft_fixture 'POST_repos_o_r_actions_workflows_nightly_yml_dispatches' ''
ft_fixture 'POST_repos_x_y_actions_workflows_nightly_yml_dispatches' ''

# === dispatch =================================================================
ft_run "dispatch" "$S" dispatch nightly.yml --ref main
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "tool line is tea" "$FT_ERR" "forgejo: tool=tea"
ft_has "request" "$(log)" 'REQ POST repos/o/r/actions/workflows/nightly.yml/dispatches {"ref":"main"}'
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_clean_output "dispatch"

ft_run "dispatch with --repo" "$S" dispatch nightly.yml --ref feat/x --repo x/y
ft_eq "exit" "$FT_RC" 0
ft_has "request on the other repo" "$(log)" 'repos/x/y/actions/workflows/nightly.yml/dispatches {"ref":"feat/x"}'

FORGEJO_TOOL=curl ft_run "dispatch, curl" "$S" dispatch nightly.yml --ref main
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "curl sends the netrc" "$(log)" "--netrc"
FORGEJO_TOOL=fj ft_run "dispatch, fj forced" "$S" dispatch nightly.yml --ref main
ft_eq "exit 69" "$FT_RC" 69
ft_eq "fj not called" "$(ft_calls fj)" 0

# A write makes one attempt and never falls back.
: >"$FT_WORK/calls.log"
STUB_TEA_FAIL=1 ft_run "tea fails" "$S" dispatch nightly.yml --ref main
ft_eq "exit 1" "$FT_RC" 1
ft_eq "curl not called" "$(ft_calls curl)" 0
STUB_TEA_404=1 ft_run "workflow not found" "$S" dispatch nightly.yml --ref main
ft_eq "exit 1 on an error body" "$FT_RC" 1
ft_lacks "no ok" "$FT_OUT" ok

ft_tools
ft_run "no tools" "$S" dispatch nightly.yml --ref main
ft_eq "exit 69" "$FT_RC" 69
ft_tools fj tea curl

# === usage ====================================================================
for args in "" "dispatch" "dispatch nightly.yml" "dispatch --ref main" "dispatch nightly.yml --ref" \
  "dispatch nightly --ref main" "dispatch ../x.yml --ref main" "dispatch a.yml b.yml --ref main" \
  "dispatch nightly.yml --ref a..b" "dispatch nightly.yml --ref main --bogus" "run nightly.yml --ref main" \
  "dispatch nightly.yml --repo"; do
  # shellcheck disable=SC2086
  ft_run "usage: $args" "$S" $args
  ft_eq "exit 64 for: [$args]" "$FT_RC" 64
done
ft_run "a ref with a space" "$S" dispatch nightly.yml --ref "a b"
ft_eq "exit 64" "$FT_RC" 64

ft_summary
