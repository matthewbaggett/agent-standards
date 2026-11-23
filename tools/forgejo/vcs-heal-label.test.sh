#!/usr/bin/env bash
# Test table for tools/forgejo/vcs-heal-label.sh. The script builds on vcs-label.sh, vcs-issue.sh,
# and vcs-pr-list.sh, so the test swaps those three for stubs that keep their state in files. See
# forgejo-test-lib.sh.
#
# Usage: tools/forgejo/vcs-heal-label.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools
unset VCS_TOKEN VCS_BIN

T="$FT_TREE/tools/forgejo"
S=vcs-heal-label.sh
ST="$FT_WORK/state"
mkdir -p "$ST"
export ST

# State: $ST/labels holds label names. $ST/prs holds one row for each pull request:
# index, state, mergeable, ci, marked (1 or 0).
cat >"$T/vcs-label.sh" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  list) while IFS= read -r n; do printf '1\t%s\td73a4a\t\n' "$n"; done <"$ST/labels" ;;
  create) echo "$2 $3 $*" >>"$ST/created"; echo "$2" >>"$ST/labels"; echo ok ;;
esac
STUB
cat >"$T/vcs-issue.sh" <<'STUB'
#!/usr/bin/env bash
# label <n> --add|--rm <name>
n="$2"; mode="$3"; name="$4"
grep -qxF "$name" "$ST/labels" || { echo "no label named: $name" >&2; exit 1; }
v=0; [ "$mode" = --add ] && v=1
awk -F'\t' -v OFS='\t' -v n="$n" -v v="$v" '$1 == n { $5 = v } { print }' "$ST/prs" >"$ST/prs.new"
cat "$ST/prs.new" >"$ST/prs"
echo ok
STUB
cat >"$T/vcs-pr-list.sh" <<'STUB'
#!/usr/bin/env bash
state=open; ci=0
while [ $# -gt 0 ]; do
  case "$1" in --state) state="$2"; shift 2 ;; --ci) ci=1; shift ;; *) shift ;; esac
done
awk -F'\t' -v s="$state" -v ci="$ci" '$5 == 1 && (s == "all" || $2 == s) {
  printf "%s\tt\th\tmain\t%s\t%s\tx\t\n", $1, $3, (ci ? $4 : "") }' "$ST/prs"
STUB
chmod +x "$T/vcs-label.sh" "$T/vcs-issue.sh" "$T/vcs-pr-list.sh"

reset() {
  : >"$ST/labels"
  : >"$ST/created"
  printf '%s\n' \
    "$(printf '10\topen\tfalse\tfailure\t0')" \
    "$(printf '11\topen\ttrue\tsuccess\t0')" \
    "$(printf '12\topen\tfalse\tpending\t0')" \
    "$(printf '13\tclosed\tfalse\tfailure\t0')" >"$ST/prs"
}
marked() { awk -F'\t' '$5 == 1 { printf "%s ", $1 }' "$ST/prs"; }
set_mark() { for n in "$@"; do awk -F'\t' -v OFS='\t' -v n="$n" '$1 == n { $5 = 1 } { print }' "$ST/prs" >"$ST/p" && mv "$ST/p" "$ST/prs"; done; }

reset
ft_run "ensure creates a red label" "$S" ensure
ft_eq "exit" "$FT_RC" 0
ft_eq "says created" "$FT_OUT" created
ft_has "name and colour" "$(cat "$ST/created")" "➕healing d73a4a"
ft_run "ensure again" "$S" ensure
ft_eq "says exists" "$FT_OUT" exists
ft_eq "one create only" "$(wc -l <"$ST/created" | tr -d ' ')" 1

reset
ft_run "add makes the label first, then marks" "$S" add 10
ft_eq "exit" "$FT_RC" 0
ft_eq "ok" "$FT_OUT" ok
ft_eq "10 is marked" "$(marked)" "10 "
ft_eq "label exists now" "$(cat "$ST/labels")" "➕healing"

ft_run "remove takes the mark off" "$S" remove 10
ft_eq "ok" "$FT_OUT" ok
ft_eq "none marked" "$(marked)" ""
ft_run "remove again is a no-op" "$S" remove 10
ft_eq "absent" "$FT_OUT" absent
ft_eq "exit" "$FT_RC" 0

reset
"$T/vcs-label.sh" create "➕healing" d73a4a >/dev/null
set_mark 10 11 12 13
ft_run "sweep clears no-worker, healthy and closed" "$S" sweep --live 10,11
ft_eq "exit" "$FT_RC" 0
ft_has "12 has no worker" "$FT_OUT" "$(printf 'cleared\t12\tno-worker')"
ft_has "11 is healthy" "$FT_OUT" "$(printf 'cleared\t11\thealthy')"
ft_has "13 is closed" "$FT_OUT" "$(printf 'cleared\t13\tclosed')"
ft_eq "only the live, sick PR keeps the mark" "$(marked)" "10 "

ft_run "sweep again changes nothing" "$S" sweep --live 10
ft_eq "no rows" "$FT_OUT" ""
ft_eq "10 kept" "$(marked)" "10 "

ft_run "sweep with no live worker clears the rest" "$S" sweep --live none
ft_has "10 cleared" "$FT_OUT" "$(printf 'cleared\t10\tno-worker')"
ft_eq "none marked" "$(marked)" ""

ft_run "10 is not matched as part of 110" "$S" sweep --live 110
ft_eq "nothing to clear" "$FT_OUT" ""

# === usage ====================================================================
ft_run "no verb" "$S"
ft_eq "exit 64" "$FT_RC" 64
ft_run "sweep needs --live" "$S" sweep
ft_eq "exit 64" "$FT_RC" 64
ft_run "bad live list" "$S" sweep --live "a,b"
ft_eq "exit 64" "$FT_RC" 64
ft_run "add needs a number" "$S" add x
ft_eq "exit 64" "$FT_RC" 64

# === the binary does the job ====================================================
# With `vcs` and $VCS_TOKEN present, the script hands the call to `vcs pr heal`. A stub stands in.
cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
exit 3
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub" VCS_TOKEN=stub-token
ft_run "binary takes the call" "$S" sweep --live none
ft_eq "stub exit passes through" "$FT_RC" 3
ft_has "args reach the binary" "$FT_OUT" "stub: pr heal sweep --live none"
unset VCS_TOKEN
ft_run "no token falls back to the Bash body" "$S" sweep --live none
ft_lacks "stub not called" "$FT_OUT" "stub:"
unset VCS_BIN

ft_summary
