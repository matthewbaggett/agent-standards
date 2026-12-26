#!/usr/bin/env bash
# Test table for consumers-scan.sh and consumers-sweep.sh. A stub `tea` on PATH answers from
# fixture files and prints the HTTP status line that `tea api -i` prints. It answers a missing
# fixture with a 404 and exit 0, as the real `tea` does.
#
# Usage: tools/consumers/consumers.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/fix"
PASS=0
FAIL=0

cat >"$WORK/bin/tea" <<'STUB'
#!/usr/bin/env bash
# api [-i] [-l <login>] <path>
[ "$1" = api ] || exit 1
shift
path=""
while [ $# -gt 0 ]; do
  case $1 in
    -i) shift ;;
    -l) shift 2 ;;
    *) path=$1; shift ;;
  esac
done
key=$(printf '%s' "$path" | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')
if [ -f "$STUB_FIX/$key" ]; then
  printf 'HTTP/2.0 200 OK\nContent-Type: application/json\n\n' >&2
  cat "$STUB_FIX/$key"
else
  printf 'HTTP/2.0 404 Not Found\n\n' >&2
  echo '{"message":"The target could not be found."}'
fi
STUB
chmod +x "$WORK/bin/tea"
export STUB_FIX="$WORK/fix"
export PATH="$WORK/bin:$PATH"
unset TEA_LOGIN

fix() { printf '%s' "$2" >"$WORK/fix/$(printf '%s' "$1" | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"; }
eq() {
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); echo "ok   $1"
  else FAIL=$((FAIL + 1)); echo "FAIL $1: wanted [$3], got [$2]"; fi
}

SELF=Grey.ooo/agent-standards
LATEST=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
OLD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

fix /user '{"login":"robot"}'
fix '/repos/search?limit=50&page=1' '{"data":[
 {"full_name":"o/app","default_branch":"main","archived":false},
 {"full_name":"o/plain","default_branch":"main","archived":false},
 {"full_name":"Grey.ooo/agent-standards","default_branch":"main","archived":false}]}'
fix '/repos/search?limit=50&page=2' '{"data":[]}'
fix '/repos/o/app/raw/.gitmodules?ref=main' '[submodule ".claude/agent-standards"]
	path = .claude/agent-standards
	url = https://git.grey.ooo/Grey.ooo/agent-standards.git'
fix '/repos/o/plain/raw/.gitmodules?ref=main' '[submodule "x"]
	path = vendor/x
	url = https://example.com/x.git'

# --- scan ----------------------------------------------------------------------------------------
REG="$WORK/registry.tsv"
"$HERE/consumers-scan.sh" --registry "$REG" 2>/dev/null
eq "scan finds the consumer only" "$(tail -n +2 "$REG" | cut -f1 | tr '\n' ' ')" "o/app "
eq "scan header" "$(head -n 1 "$REG" | tr '\t' ',')" "repo,branch,archived,path,first_seen,status"
eq "scan reads the submodule path" "$(tail -n +2 "$REG" | cut -f4)" ".claude/agent-standards"

# A second scan keeps first_seen.
sed -i.bak 's/\t[0-9-]*\tactive$/\t2020-01-01\tactive/' "$REG"
"$HERE/consumers-scan.sh" --registry "$REG" 2>/dev/null
eq "scan keeps first_seen" "$(tail -n +2 "$REG" | cut -f5)" "2020-01-01"

# A repo that no longer matches stays, marked gone.
fix '/repos/o/app/raw/.gitmodules?ref=main' '[submodule "x"]
	path = vendor/x
	url = https://example.com/x.git'
"$HERE/consumers-scan.sh" --registry "$REG" 2>/dev/null
eq "scan marks a lost repo gone" "$(tail -n +2 "$REG" | cut -f6)" "gone"

# --dry-run writes nothing.
rm -f "$REG"
"$HERE/consumers-scan.sh" --registry "$REG" --dry-run >/dev/null 2>&1
eq "dry run writes no file" "$([ -e "$REG" ] && echo yes || echo no)" "no"

# --- sweep ---------------------------------------------------------------------------------------
HOOKS="vcs-guard.sh check-local-credentials.sh check-workroot-branch.sh triage-loop-stop.sh parallel-skills.sh heal-main.sh refresh-main.sh reap-stacks.sh headroom.sh stop-stack.sh worktree-create.sh worktree-remove.sh worktree-fleet.sh worktree-common.sh project-state.sh run-late-checklists.sh"
listing='['
for h in $HOOKS; do listing="$listing{\"name\":\"$h\",\"type\":\"symlink\"},"; done
listing="${listing%,}]"

printf 'repo\tbranch\tarchived\tpath\tfirst_seen\tstatus\no/app\tmain\tfalse\t.claude/agent-standards\t2026-01-01\tactive\no/old\tmain\ttrue\t.claude/agent-standards\t2026-01-01\tactive\no/lost\tmain\tfalse\t.claude/agent-standards\t2026-01-01\tgone\n' >"$REG"

fix "/repos/$SELF" '{"default_branch":"main"}'
fix "/repos/$SELF/branches/main" "{\"commit\":{\"id\":\"$LATEST\"}}"
fix '/repos/o/app/branches/main' '{"name":"main"}'
fix '/repos/o/app/contents/.claude/agent-standards?ref=main' "{\"type\":\"submodule\",\"sha\":\"$LATEST\"}"
fix '/repos/o/app/raw/.claude/agent-standards.stamp?ref=main' "$LATEST"
fix '/repos/o/app/contents/.claude/hooks?ref=main' "$listing"
fix '/repos/o/app/raw/.claude/check-wiring.sh?ref=main' '#!/bin/sh'
fix '/repos/o/app/raw/.claude/settings.json?ref=main' '{}'

row() { "$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null | tail -n +2 | cut -f"$1"; }

rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || rc=$?
eq "sweep: a current full install is ok" "$(cut -f9 <<<"$out" | tail -n 1)" "ok"
eq "sweep: ok exits 0" "$rc" "0"
eq "sweep skips archived and gone rows" "$(tail -n +2 <<<"$out" | wc -l | tr -d ' ')" "1"

# Behind: the pin differs and the compare call counts 3 commits. The stamp matches the pin.
fix '/repos/o/app/contents/.claude/agent-standards?ref=main' "{\"type\":\"submodule\",\"sha\":\"$OLD\"}"
fix '/repos/o/app/raw/.claude/agent-standards.stamp?ref=main' "$OLD"
fix "/repos/$SELF/compare/$OLD...$LATEST" '{"total_commits":3}'
rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || rc=$?
eq "sweep: a lagging pin is behind" "$(tail -n 1 <<<"$out" | cut -f9)" "behind"
eq "sweep: behind counts the commits" "$(tail -n 1 <<<"$out" | cut -f3)" "3"
eq "sweep: behind exits 1" "$rc" "1"

# Incomplete: a stamp that differs from the pin.
fix '/repos/o/app/raw/.claude/agent-standards.stamp?ref=main' "$LATEST"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: a stale stamp is incomplete" "$(tail -n 1 <<<"$out" | cut -f4,9 | tr '\t' ' ')" "stale incomplete"

# Incomplete: a missing stamp file, a missing hook, and a missing settings file.
rm "$WORK/fix/$(printf '%s' '/repos/o/app/raw/.claude/agent-standards.stamp?ref=main' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
fix '/repos/o/app/contents/.claude/hooks?ref=main' '[{"name":"vcs-guard.sh","type":"symlink"},{"name":"headroom.sh","type":"file"}]'
rm "$WORK/fix/$(printf '%s' '/repos/o/app/raw/.claude/settings.json?ref=main' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: a missing stamp reads missing" "$(tail -n 1 <<<"$out" | cut -f4)" "missing"
eq "sweep: a real file is not a symlink" "$(tail -n 1 <<<"$out" | cut -f5)" "15"
eq "sweep: a missing settings file" "$(tail -n 1 <<<"$out" | cut -f6)" "missing"

# The restamp job and the wiring check in CI. Reset to a current full install first.
fix '/repos/o/app/contents/.claude/agent-standards?ref=main' "{\"type\":\"submodule\",\"sha\":\"$LATEST\"}"
fix '/repos/o/app/raw/.claude/agent-standards.stamp?ref=main' "$LATEST"
fix '/repos/o/app/contents/.claude/hooks?ref=main' "$listing"
fix '/repos/o/app/raw/.claude/settings.json?ref=main' '{}'
TPL="$HERE/../../templates/workflows/restamp-agent-standards.yml"
fix '/repos/o/app/contents/.github/workflows?ref=main' '[{"name":"ci.yml","type":"file"}]'
fix '/repos/o/app/raw/.github/workflows/ci.yml?ref=main' 'steps: [checkout]'
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: no restamp workflow is missing" "$(tail -n 1 <<<"$out" | cut -f7,8,9 | tr '\t' ' ')" "missing none incomplete"

fix '/repos/o/app/contents/.github/workflows?ref=main' '[{"name":"ci.yml","type":"file"},{"name":"restamp-agent-standards.yml","type":"file"}]'
fix '/repos/o/app/raw/.github/workflows/restamp-agent-standards.yml?ref=main' "$(cat "$TPL")"
fix '/repos/o/app/raw/.github/workflows/ci.yml?ref=main' 'with:
  submodules: true'
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: submodules without the wiring step" "$(tail -n 1 <<<"$out" | cut -f7,8,9 | tr '\t' ' ')" "ok no-step incomplete"

fix '/repos/o/app/raw/.github/workflows/ci.yml?ref=main' '- run: .claude/agent-standards/hooks/check-wiring.sh --ci'
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: the wiring step without submodules" "$(tail -n 1 <<<"$out" | cut -f8)" "no-submodules"

fix '/repos/o/app/raw/.github/workflows/ci.yml?ref=main' 'with:
  submodules: true
run: .claude/agent-standards/hooks/check-wiring.sh --ci'
rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || rc=$?
eq "sweep: a restamp workflow and a wired ci is ok" "$(tail -n 1 <<<"$out" | cut -f7,8,9 | tr '\t' ' ')" "ok ok ok"
eq "sweep: that exits 0" "$rc" "0"

fix '/repos/o/app/raw/.github/workflows/restamp-agent-standards.yml?ref=main' "$(cat "$TPL")
# old"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: a stale restamp workflow" "$(tail -n 1 <<<"$out" | cut -f7)" "stale"

rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG" --ci-gaps 2>/dev/null) || rc=$?
eq "sweep --ci-gaps prints the faulty row" "$(tail -n +2 <<<"$out" | cut -f1)" "o/app"
eq "sweep --ci-gaps exits 1 on a gap" "$rc" "1"
fix '/repos/o/app/raw/.github/workflows/restamp-agent-standards.yml?ref=main' "$(cat "$TPL")"
rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG" --ci-gaps 2>/dev/null) || rc=$?
eq "sweep --ci-gaps prints no row when clean" "$(tail -n +2 <<<"$out" | wc -l | tr -d ' ')" "0"
eq "sweep --ci-gaps exits 0 when clean" "$rc" "0"

# The actions address. With .claude/actions-url, the current copy names the mirror, as
# bin/install.sh renders it, and a raw copy of the template is stale.
fix '/repos/o/app/raw/.claude/actions-url?ref=main' '# the mirror
https://git.example.invalid'
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: with an actions address, a raw template copy is stale" "$(tail -n 1 <<<"$out" | cut -f7)" "stale"
fix '/repos/o/app/raw/.github/workflows/restamp-agent-standards.yml?ref=main' "$("$HERE/../../bin/render-workflow.sh" "$TPL" https://git.example.invalid)"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: with an actions address, the rendered copy is ok" "$(tail -n 1 <<<"$out" | cut -f7)" "ok"
rm -f "$WORK/fix/$(printf '%s' '/repos/o/app/raw/.claude/actions-url?ref=main' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
fix '/repos/o/app/raw/.github/workflows/restamp-agent-standards.yml?ref=main' "$(cat "$TPL")"

# Own copies. The list comes through the API. A comment, a blank line, and a CRLF end are handled.
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: no own-copies file counts 0" "$(tail -n 1 <<<"$out" | cut -f10)" "0"
CR=$'\r'
fix '/repos/o/app/raw/.claude/own-copies?ref=main' "# the list
.claude/skills/dev-session  The room needs a custom role

.claude/commands/whats-next.md	Local wording${CR}
"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" 2>/dev/null) || true
eq "sweep: own counts the listed paths" "$(tail -n 1 <<<"$out" | cut -f10)" "2"
eq "sweep: own never changes the verdict" "$(tail -n 1 <<<"$out" | cut -f9)" "ok"
eq "sweep: no flag prints no detail" "$(grep -c 'dev-session' <<<"$out" || true)" "0"
out=$("$HERE/consumers-sweep.sh" --registry "$REG" --own-copies 2>/dev/null) || true
eq "sweep --own-copies prints the detail header" "$(grep -c '^repo	path	reason$' <<<"$out")" "1"
eq "sweep --own-copies prints a path and its reason" "$(grep '^o/app	.claude/skills/dev-session	' <<<"$out" | cut -f3)" "The room needs a custom role"
eq "sweep --own-copies handles a tab and a CRLF" "$(grep 'whats-next' <<<"$out" | cut -f3 | tr -d '\r')" "Local wording"
rm "$WORK/fix/$(printf '%s' '/repos/o/app/raw/.claude/own-copies?ref=main' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"

# A consumer that the token can't read. No fixture answers for o/private, so each call is a 404.
# The sweep must name it. A row of `missing` and `n/a` would drop it from --ci-gaps.
REG2="$WORK/registry-private.tsv"
printf 'repo\tbranch\tarchived\tpath\tfirst_seen\tstatus\no/app\tmain\tfalse\t.claude/agent-standards\t2026-01-01\tactive\no/private\tmain\tfalse\t.claude/agent-standards\t2026-01-01\tactive\n' >"$REG2"
rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG2" 2>"$WORK/err") || rc=$?
eq "sweep: an unreadable consumer is unreadable" "$(grep '^o/private' <<<"$out" | cut -f2-10 | tr '\t' ' ')" "? ? ? ? ? ? ? unreadable 0"
eq "sweep: an unreadable consumer exits 1" "$rc" "1"
eq "sweep: the count names the unreadable" "$(tail -n 1 "$WORK/err")" "consumers: 1 ok, 0 behind, 0 incomplete, 1 unreadable"
rc=0; out=$("$HERE/consumers-sweep.sh" --registry "$REG2" --ci-gaps 2>/dev/null) || rc=$?
eq "sweep --ci-gaps prints the unreadable row" "$(tail -n +2 <<<"$out" | cut -f1,9 | tr '\t' ' ')" "o/private unreadable"
eq "sweep --ci-gaps exits 1 on an unreadable consumer" "$rc" "1"
rc=0; out=$("$HERE/consumers-restamp-pr.sh" --repo o/private --registry "$REG2" 2>"$WORK/err") || rc=$?
eq "plan: an unreadable consumer exits 1" "$rc" "1"
eq "plan: an unreadable consumer prints no plan" "$out" ""
eq "plan: it says that it can't read the repo" "$(grep -c "can't read o/private" "$WORK/err")" "1"

# The restamp plan. A stub sweep stands in for the API.
cat >"$WORK/sweep-gap" <<'SW'
#!/usr/bin/env bash
printf 'repo\tpin\tbehind\tstamp\thooks\twiring\trestamp\tci\tverdict\n'
printf 'o/app\taaaaaaaaa\t0\tok\t0\tok\tmissing\tnone\tincomplete\n'
exit 1
SW
printf '#!/usr/bin/env bash\nprintf "repo\\n"\nexit 0\n' >"$WORK/sweep-clean"
chmod +x "$WORK/sweep-gap" "$WORK/sweep-clean"
out=$(CONSUMERS_SWEEP="$WORK/sweep-gap" "$HERE/consumers-restamp-pr.sh" --repo o/app 2>/dev/null); rc=$?
eq "plan: exits 0" "$rc" "0"
eq "plan: names the restamp workflow" "$(grep -c 'add .github/workflows/restamp-agent-standards.yml' <<<"$out")" "1"
eq "plan: names the wiring workflow" "$(grep -c 'add .github/workflows/check-agent-standards-wiring.yml' <<<"$out")" "1"
out=$(CONSUMERS_SWEEP="$WORK/sweep-clean" "$HERE/consumers-restamp-pr.sh" --repo o/app 2>/dev/null)
eq "plan: a consumer that lacks nothing prints nothing" "$out" ""
rc=0; "$HERE/consumers-restamp-pr.sh" >/dev/null 2>&1 || rc=$?
eq "plan: no --repo exits 64" "$rc" "64"

# --- restamp pull request, --open -----------------------------------------------------------------
# A stub `curl` answers each read from a fixture file and logs each write. A missing fixture is a
# failed call, as `curl -f` makes it. A stub `vcs` logs the pull request call.
mkdir -p "$WORK/openbin"
cat >"$WORK/openbin/curl" <<'STUB'
#!/usr/bin/env bash
method=GET data="" url=""
while [ $# -gt 0 ]; do
  case $1 in
    -X) method=$2; shift 2 ;;
    -d) data=$2; shift 2 ;;
    -H) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
path=${url#*/api/v1}
if [ "$method" != GET ]; then
  printf '%s %s %s\n' "$method" "$path" "$(jq -c 'del(.content)' <<<"$data")" >>"$STUB_LOG"
  echo '{}'
  exit 0
fi
key=$(printf '%s' "$path" | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')
[ -f "$STUB_FIX/$key" ] || exit 22
cat "$STUB_FIX/$key"
STUB
cat >"$WORK/openbin/vcs" <<'STUB'
#!/usr/bin/env bash
echo "vcs $*" >>"$STUB_LOG"
printf '7\thttps://x/o/app/pulls/7\n'
STUB
chmod +x "$WORK/openbin/curl" "$WORK/openbin/vcs"
export STUB_LOG="$WORK/writes"

open_pr() {
  : >"$STUB_LOG"
  rc=0
  out=$(PATH="$WORK/openbin:$PATH" VCS_BIN="$WORK/openbin/vcs" CONSUMERS_SWEEP="$WORK/sweep-gap" \
    "$HERE/consumers-restamp-pr.sh" --repo o/app --open 2>"$WORK/err") || rc=$?
}

fix '/repos/o/app' '{"default_branch":"main"}'
fix '/repos/o/app/pulls?state=all&limit=50&page=1' '[]'
rm -f "$WORK/fix/$(printf '%s' '/repos/o/app/branches/fix/restamp-agent-standards' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
for f in restamp-agent-standards check-agent-standards-wiring; do
  rm -f "$WORK/fix/$(printf '%s' "/repos/o/app/contents/.github/workflows/$f.yml?ref=main" | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
done
open_pr
eq "open: exits 0" "$rc" "0"
eq "open: prints the new pull request" "$out" "opened https://x/o/app/pulls/7"
eq "open: the first file makes the branch" "$(sed -n 1p "$STUB_LOG" | cut -d' ' -f1,2) $(sed -n 1p "$STUB_LOG" | cut -d' ' -f3- | jq -r '.branch + " " + .new_branch')" "POST /repos/o/app/contents/.github/workflows/restamp-agent-standards.yml main fix/restamp-agent-standards"
eq "open: the second file goes on that branch" "$(sed -n 2p "$STUB_LOG" | cut -d' ' -f3- | jq -r '.branch + " " + (.new_branch // "-")')" "fix/restamp-agent-standards -"
eq "open: it opens one pull request from that branch" "$(grep -c '^vcs pr create .*--repo o/app .*--head fix/restamp-agent-standards --base main' "$STUB_LOG")" "1"

fix '/repos/o/app/pulls?state=all&limit=50&page=1' '[{"state":"open","merged":false,"html_url":"https://x/o/app/pulls/3","head":{"ref":"fix/restamp-agent-standards"}}]'
fix '/repos/o/app/pulls?state=all&limit=50&page=2' '[]'
open_pr
eq "open: an open pull request stays the only one" "$out" "already open https://x/o/app/pulls/3"
eq "open: it writes nothing then" "$(wc -l <"$STUB_LOG" | tr -d ' ')" "0"

# The head branch is gone, so the forge keeps its name in `label` only.
fix '/repos/o/app/pulls?state=all&limit=50&page=1' '[{"state":"closed","merged":false,"html_url":"https://x/o/app/pulls/3","head":{"ref":"refs/pull/3/head","label":"fix/restamp-agent-standards"}}]'
open_pr
eq "open: a closed pull request stays closed" "$out" "not opened, a person closed https://x/o/app/pulls/3"
eq "open: it writes nothing for a closed one" "$(wc -l <"$STUB_LOG" | tr -d ' ')" "0"

rm -f "$WORK/fix/$(printf '%s' '/repos/o/app/pulls?state=all&limit=50&page=1' | sed 's/[^A-Za-z0-9][^A-Za-z0-9]*/_/g')"
open_pr
eq "open: a failed list of pull requests exits 1" "$rc" "1"
eq "open: it writes nothing then either" "$(wc -l <"$STUB_LOG" | tr -d ' ')" "0"

# A merged one does not stop a new one. The branch stayed, and one file on it is stale.
fix '/repos/o/app/pulls?state=all&limit=50&page=1' '[{"state":"closed","merged":true,"html_url":"https://x/o/app/pulls/3","head":{"ref":"fix/restamp-agent-standards"}}]'
fix '/repos/o/app/branches/fix/restamp-agent-standards' '{}'
fix '/repos/o/app/contents/.github/workflows/restamp-agent-standards.yml?ref=fix/restamp-agent-standards' '{"sha":"abc","content":"b2xk"}'
fix '/repos/o/app/contents/.github/workflows/check-agent-standards-wiring.yml?ref=fix/restamp-agent-standards' "{\"sha\":\"def\",\"content\":\"$(base64 <"$HERE/../../templates/workflows/check-agent-standards-wiring.yml" | tr -d '\n')\"}"
open_pr
eq "open: a merged pull request allows a new one" "$out" "opened https://x/o/app/pulls/7"
eq "open: a stale file is updated, a current one is not" "$(grep -c '^PUT /repos/o/app/contents/.github/workflows/restamp-agent-standards.yml' "$STUB_LOG") $(grep -c 'wiring.yml' "$STUB_LOG")" "1 0"
eq "open: the update names the old file" "$(sed -n 1p "$STUB_LOG" | cut -d' ' -f3- | jq -r .sha)" "abc"

# --- repair each gap in the findings ------------------------------------------------------------
cat >"$WORK/restamp-stub" <<'STUB'
#!/usr/bin/env bash
case $2 in
  o/bad) echo "consumers-restamp-pr: can't write to o/bad" >&2; exit 1 ;;
  *) echo "opened https://x/$2/pulls/1 ($3)" ;;
esac
STUB
chmod +x "$WORK/restamp-stub"
cat >"$WORK/findings" <<'F'
hourly-qc: CI on main is red: https://x/run/1
hourly-qc: consumer o/bad lacks the restamp job (restamp=missing, ci=none). Plan: x
hourly-qc: consumer o/app lacks the restamp job (restamp=stale, ci=ok). Plan: x
hourly-qc: could not read 1 consumers, so their restamp job is unchecked: o/hidden
F
rc=0; out=$(CONSUMERS_RESTAMP_PR="$WORK/restamp-stub" "$HERE/consumers-repair.sh" "$WORK/findings") || rc=$?
eq "repair: a failed consumer exits 1" "$rc" "1"
eq "repair: it goes on after a failed one" "$out" "consumer-repair: o/bad: consumers-restamp-pr: can't write to o/bad
consumer-repair: o/app: opened https://x/o/app/pulls/1 (--open)"
printf 'hourly-qc: ok\n' >"$WORK/findings"
rc=0; out=$(CONSUMERS_RESTAMP_PR="$WORK/restamp-stub" "$HERE/consumers-repair.sh" "$WORK/findings") || rc=$?
eq "repair: no gap does nothing and exits 0" "$rc:$out" "0:"
rc=0; "$HERE/consumers-repair.sh" "$WORK/none" >/dev/null 2>&1 || rc=$?
eq "repair: no findings file exits 64" "$rc" "64"

# A missing registry is a usage error.
rc=0; "$HERE/consumers-sweep.sh" --registry "$WORK/none.tsv" >/dev/null 2>&1 || rc=$?
eq "sweep: no registry exits 64" "$rc" "64"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
