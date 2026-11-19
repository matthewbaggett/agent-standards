#!/usr/bin/env bash
# Test table for consumers-canary.sh. It builds a scratch source repo from this working tree
# (commit v1), then a second commit v2 that breaks the installer. Scratch consumer repos sit in a
# directory that CONSUMER_CLONE_BASE points to. No network. Needs git, jq, tar.
#
# Usage: tools/consumers/consumers-canary.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

# Each `check` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

for t in git jq tar; do
  command -v "$t" >/dev/null 2>&1 || { echo "consumers-canary.test: $t is not installed" >&2; exit 2; }
done

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
CANARY="$REPO/tools/consumers/consumers-canary.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
GIT=(git -c user.name=test -c user.email=test@example.invalid -c init.defaultBranch=main)
PASS=0
FAIL=0

# The wiring check lists a missing fj or tea. Stubs keep the cases about the wiring.
mkdir -p "$TMP/stubs"
for t in fj tea; do
  printf '#!/bin/sh\necho "stub https://git.example.invalid robot"\n' >"$TMP/stubs/$t"
  chmod +x "$TMP/stubs/$t"
done
export PATH="$TMP/stubs:$PATH"

check() { # description, status
  if [ "$2" -eq 0 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL $1"; printf '    %s\n' "${OUT//$'\n'/$'\n    '}"; fi
}
has() { printf '%s' "$OUT" | grep -qF -- "$1"; }

# --- The source: v1 is this tree, v2 drops a hook the installer links ----------
SRC="$TMP/src"
mkdir "$SRC"
(cd "$REPO" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$SRC"
"${GIT[@]}" -C "$SRC" init -q
"${GIT[@]}" -C "$SRC" add -A
"${GIT[@]}" -C "$SRC" commit -q -m v1
V1=$(git -C "$SRC" rev-parse HEAD)
"${GIT[@]}" -C "$SRC" rm -q hooks/vcs-guard.sh
"${GIT[@]}" -C "$SRC" commit -q -m v2
V2=$(git -C "$SRC" rev-parse HEAD)

# --- The consumers -------------------------------------------------------------
BASE="$TMP/base"
mkdir -p "$BASE/Grey.ooo"
# make_consumer <name> <pin>: a repo with the installer's output at <pin>.
make_consumer() {
  local name=$1 pin=$2 w="$TMP/w-$1"
  mkdir "$w"
  "${GIT[@]}" -C "$w" init -q
  printf '# %s\n\n@.claude/agent-standards/CLAUDE.md\n\n## Quality gate\n\n| Check | Command |\n|---|---|\n| test | make test |\n' "$name" >"$w/CLAUDE.md"
  printf '[submodule ".claude/agent-standards"]\n\tpath = .claude/agent-standards\n\turl = https://git.example.invalid/Grey.ooo/agent-standards.git\n' >"$w/.gitmodules"
  mkdir -p "$w/.claude"
  git clone -q --no-checkout "$SRC" "$w/.claude/agent-standards"
  git -C "$w/.claude/agent-standards" checkout -q --detach "$pin"
  (cd "$w" && .claude/agent-standards/bin/install.sh >/dev/null 2>&1)
  # Keep the checkout out of the commit. Record a gitlink instead, as a submodule does.
  rm -rf "$w/.claude/agent-standards/.git.keep"
  "${GIT[@]}" -C "$w" add -A -- . ':!.claude/agent-standards'
  "${GIT[@]}" -C "$w" update-index --add --cacheinfo "160000,$pin,.claude/agent-standards"
  "${GIT[@]}" -C "$w" commit -q -m "install at ${pin:0:9}"
  git clone -q --bare "$w" "$BASE/Grey.ooo/$name.git"
}
make_consumer alpha "$V1"
make_consumer beta "$V1"

registry() { # lines of repo, then the header
  printf 'repo\tbranch\tarchived\tpath\tfirst_seen\tstatus\n'
  for r in "$@"; do printf 'Grey.ooo/%s\tmain\tfalse\t.claude/agent-standards\t2026-11-02\tactive\n' "$r"; done
}
canary() { # args...
  OUT=$(CONSUMER_CLONE_BASE="file://$BASE" "$CANARY" --source "$SRC" "$@" 2>&1)
  RC=$?
}

# 1. A good change: both consumers are ok, exit 0.
registry alpha beta >"$TMP/reg.tsv"
canary --registry "$TMP/reg.tsv" --pin "$V1" --count 2
[ "$RC" -eq 0 ] && has "ok       Grey.ooo/alpha" && has "ok       Grey.ooo/beta"; check "a good change leaves both consumers ok" $?

# 2. A breaking change: the consumer passed before, so it is named and the exit is 1.
canary --registry "$TMP/reg.tsv" --pin "$V2" --count 2
[ "$RC" -eq 1 ] && has "breaks   Grey.ooo/alpha" && has "This change would break:"; check "a change that breaks a consumer exits 1 and names it" $?

# 3. A consumer that was already broken is not blamed. Its failing settings.json fails the old pin.
"${GIT[@]}" clone -q "$BASE/Grey.ooo/beta.git" "$TMP/fix-beta"
rm "$TMP/fix-beta/.claude/settings.json"
"${GIT[@]}" -C "$TMP/fix-beta" commit -q -am "break the settings"
"${GIT[@]}" -C "$TMP/fix-beta" push -q origin HEAD:main
registry beta >"$TMP/reg-beta.tsv"
canary --registry "$TMP/reg-beta.tsv" --pin "$V1" --count 1
# The install at the new pin repairs settings.json, so beta passes at V1.
[ "$RC" -eq 0 ]; check "a consumer that the install repairs passes" $?
canary --registry "$TMP/reg-beta.tsv" --pin "$V2" --count 1
[ "$RC" -eq 0 ] && has "broken   Grey.ooo/beta" && ! has "This change would break"; check "a consumer that was already broken is not blamed" $?

# 4. A clone that fails is skipped. The job goes on, and the exit is 0.
registry ghost >"$TMP/reg-ghost.tsv"
canary --registry "$TMP/reg-ghost.tsv" --pin "$V1" --count 1
[ "$RC" -eq 0 ] && has "skipped  Grey.ooo/ghost"; check "an unreachable consumer is skipped" $?

# 5. Archived, gone, and header rows never run.
{
  registry alpha
  printf 'Grey.ooo/beta\tmain\ttrue\t.claude/agent-standards\t2026-11-02\tactive\n'
  printf 'Grey.ooo/ghost\tmain\tfalse\t.claude/agent-standards\t2026-11-02\tgone\n'
} >"$TMP/reg-mix.tsv"
canary --registry "$TMP/reg-mix.tsv" --pin "$V1" --count 3
has "testing 1 of 1" && ! has "ghost" && ! has "beta"; check "only active and unarchived rows are picked" $?

# 6. The pick is stable for a pin and rotates between pins.
registry alpha beta >"$TMP/reg2.tsv"
canary --registry "$TMP/reg2.tsv" --pin "$V1" --count 1
first=$(printf '%s' "$OUT" | grep '^== ')
canary --registry "$TMP/reg2.tsv" --pin "$V1" --count 1
[ "$first" = "$(printf '%s' "$OUT" | grep '^== ')" ]; check "the same pin picks the same consumers" $?

# 7. A usage error exits 64.
canary --count x
[ "$RC" -eq 64 ]; check "a bad --count exits 64" $?

echo "consumers-canary.test: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
