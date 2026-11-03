#!/usr/bin/env bash
# Test table for tools/forgejo/forgejo-secret.sh. Stubs `fj`, `tea`, and `curl` on PATH. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/forgejo-secret.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init

S=forgejo-secret.sh

log() { cat "$FT_WORK/calls.log"; }

ft_tools fj tea curl
ft_fixture 'repos_o_r_actions_secrets_limit_50_page_1' \
  '[{"name":"DEPLOY_KEY","created_at":"2026-10-01T10:00:00Z"},{"name":"TOKEN","created_at":null}]'
ft_fixture 'repos_o_r_actions_secrets_limit_50_page_2' '[]'
ft_fixture 'repos_x_y_actions_secrets_limit_50_page_1' '[{"name":"OTHER","created_at":"2026-10-02T00:00:00Z"}]'
ft_fixture 'repos_x_y_actions_secrets_limit_50_page_2' '[]'
ft_fixture 'PUT_repos_o_r_actions_secrets_DEPLOY_KEY' ''
ft_fixture 'DELETE_repos_o_r_actions_secrets_DEPLOY_KEY' ''

printf 'hunter2\n' >"$FT_WORK/val.txt"
printf 'line one\nline two\n\n' >"$FT_WORK/multi.txt"
: >"$FT_WORK/empty.txt"

# === list =====================================================================
ft_run "list" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line is tea" "$FT_ERR" "forgejo: tool=tea"
ft_eq "no fj call" "$(ft_calls fj)" 0
ft_eq "rows" "$FT_OUT" "$(printf 'DEPLOY_KEY\t2026-10-01T10:00:00Z\nTOKEN\t')"
ft_clean_output "list"
ft_run "list with --repo" "$S" list --repo x/y
ft_eq "row" "$FT_OUT" "$(printf 'OTHER\t2026-10-02T00:00:00Z')"
FORGEJO_TOOL=curl ft_run "list, curl" "$S" list
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
FORGEJO_TOOL=fj ft_run "list, fj forced" "$S" list
ft_eq "exit 69" "$FT_RC" 69
ft_run "list takes no name" "$S" list NAME
ft_eq "exit 64" "$FT_RC" 64

# === set ======================================================================
ft_run "set from a file" "$S" set DEPLOY_KEY --value-file "$FT_WORK/val.txt"
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ PUT repos/o/r/actions/secrets/DEPLOY_KEY {"data":"hunter2"}'
ft_lacks "the value is not on a command line" "$(grep -E '^(tea|curl|fj) ' "$FT_WORK/calls.log")" hunter2
ft_lacks "the value is not on stdout" "$FT_OUT" hunter2
ft_lacks "the value is not on stderr" "$FT_ERR" hunter2

ft_run "set from stdin" "$S" set DEPLOY_KEY --value-file - <"$FT_WORK/val.txt"
ft_eq "exit" "$FT_RC" 0
ft_has "request" "$(log)" '{"data":"hunter2"}'

ft_run "set from a multi-line file keeps inner newlines" "$S" set DEPLOY_KEY --value-file "$FT_WORK/multi.txt"
ft_eq "exit" "$FT_RC" 0
ft_has "request" "$(log)" '{"data":"line one\nline two"}'

STUB_V=fromenv ft_run "set from an environment variable" "$S" set DEPLOY_KEY --from-env STUB_V
ft_eq "exit" "$FT_RC" 0
ft_has "request" "$(log)" '{"data":"fromenv"}'

FORGEJO_TOOL=curl ft_run "set, curl" "$S" set DEPLOY_KEY --value-file "$FT_WORK/val.txt"
ft_eq "exit" "$FT_RC" 0
ft_has "tool line" "$FT_ERR" "forgejo: tool=curl"
ft_has "netrc" "$(log)" "--netrc"
ft_lacks "the value is not on the curl command line" "$(grep -E '^curl ' "$FT_WORK/calls.log")" hunter2

ft_run "set with an empty file" "$S" set DEPLOY_KEY --value-file "$FT_WORK/empty.txt"
ft_eq "exit 64" "$FT_RC" 64
ft_eq "no tool ran" "$(ft_calls tea)$(ft_calls curl)" "00"
ft_run "set with a missing file" "$S" set DEPLOY_KEY --value-file "$FT_WORK/none.txt"
ft_eq "exit 64" "$FT_RC" 64
ft_run "set with an unset variable" "$S" set DEPLOY_KEY --from-env STUB_NOT_SET
ft_eq "exit 64" "$FT_RC" 64
ft_run "set with no source" "$S" set DEPLOY_KEY
ft_eq "exit 64" "$FT_RC" 64
STUB_V=x ft_run "set with two sources" "$S" set DEPLOY_KEY --value-file "$FT_WORK/val.txt" --from-env STUB_V
ft_eq "exit 64" "$FT_RC" 64
ft_run "set with a bad name" "$S" set 9BAD --value-file "$FT_WORK/val.txt"
ft_eq "exit 64" "$FT_RC" 64
ft_run "set with a value argument" "$S" set DEPLOY_KEY hunter2
ft_eq "exit 64" "$FT_RC" 64
ft_eq "no tool ran" "$(ft_calls tea)$(ft_calls curl)" "00"

STUB_TEA_FAIL=1 FORGEJO_TOOL=tea ft_run "set, tea fails" "$S" set DEPLOY_KEY --value-file "$FT_WORK/val.txt"
ft_eq "exit 1" "$FT_RC" 1
ft_lacks "the failure message holds no value" "$FT_ERR" hunter2
ft_eq "no fallback to curl" "$(ft_calls curl)" 0

# === delete ===================================================================
ft_run "delete" "$S" delete DEPLOY_KEY
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_has "request" "$(log)" 'REQ DELETE repos/o/r/actions/secrets/DEPLOY_KEY'
ft_run "delete, not found" "$S" delete MISSING
ft_eq "exit 1" "$FT_RC" 1
ft_run "delete with no name" "$S" delete
ft_eq "exit 64" "$FT_RC" 64
ft_run "unknown verb" "$S" frob
ft_eq "exit 64" "$FT_RC" 64
ft_run "no verb" "$S"
ft_eq "exit 64" "$FT_RC" 64

# === no tool ==================================================================
ft_tools
ft_run "no tool" "$S" list
ft_eq "exit 69" "$FT_RC" 69

ft_summary
