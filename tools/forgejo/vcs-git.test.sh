#!/usr/bin/env bash
# Test for the checked git scripts: vcs-host.sh, vcs-commit.sh, vcs-push.sh, and vcs-rebase.sh.
# vcs-branch.sh and vcs-merge.sh are thin wrappers of the vcs binary now. Their test is
# vcs-bin-wrappers.test.sh. Run it from anywhere:  tools/forgejo/vcs-git.test.sh
#
# Each case runs a script in a scratch repository. The repository's `origin` address says
# `github.com` or `git.grey.ooo`, and a separate push address points at a local bare repository.
# So one test covers the GitHub host and the Forgejo host with no network.
#
# The scripts run from a copy of this folder. A stub `lint-prose.sh` sits where the real linter
# would, and a stub `vale` is on PATH, so a prose case fails for the right reason.
#
# Needs git and bash. Exit 0 when every case passes.
# The `A && ok || bad` lines are on purpose: ok and bad always succeed. The single-quoted printf
# text is the body of a stub script, so it must not expand here.
# shellcheck disable=SC2015,SC2016
set -uo pipefail
# A pipeline run of check-wiring.sh --ci only warns on drift. These cases test the local mode.
unset GITHUB_ACTIONS GITHUB_BASE_REF CI

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_COMMON_DIR
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
# No editor opens for a merge commit: CI has no terminal and no EDITOR.
export GIT_EDITOR=true GIT_MERGE_AUTOEDIT=no

TREE="$TMP/tree"
mkdir -p "$TREE/tools/forgejo" "$TREE/tools/vale" "$TMP/stubbin"
cp "$HERE"/forgejo-lib.sh "$HERE"/vcs-host.sh "$HERE"/vcs-commit.sh "$HERE"/vcs-push.sh "$HERE"/vcs-rebase.sh "$TREE/tools/forgejo/"
# The linter stub fails on the word Utilize and passes every other text.
cat >"$TREE/tools/vale/lint-prose.sh" <<'EOF'
#!/usr/bin/env bash
if grep -q Utilize "$1"; then echo "line 1: Utilize"; exit 1; fi
exit 0
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/stubbin/vale"
# The tea stub lists one login. It answers the branch rename call by renaming the branch in the
# bare repo of the forgejo test repo, and it logs each call.
cat >"$TMP/stubbin/tea" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *"login list"*) echo "forgejo-mcp https://git.grey.ooo git.grey.ooo robot"; exit 0 ;;
esac
printf '%s\n' "$*" >>"$TEA_LOG"
path="" data=""
while [ $# -gt 0 ]; do
  case "$1" in
    repos/*) path="$1" ;;
    -d) data="${2#@}"; shift ;;
  esac
  shift
done
old="${path##*/branches/}"; old="${old//%2F//}"
new="$(sed -E 's/.*"name":"([^"]*)".*/\1/' "$data")"
git -C "$TEA_BARE" branch -m "$old" "$new" || exit 1
printf '{"name":"%s"}\n' "$new"
EOF
chmod +x "$TREE/tools/vale/lint-prose.sh" "$TMP/stubbin/vale" "$TMP/stubbin/tea"
export TEA_LOG="$TMP/tea.log" TEA_BARE="$TMP/fg.bare"
S="$TREE/tools/forgejo"

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '     %s\n' "$2"; return 0; }

# new_repo <name> <origin url>: a repository on main with one commit, a bare push target, a
# conforming branch lint, and a wiring stub. It prints the path.
new_repo() {
  local d="$TMP/$1" bare="$TMP/$1.bare"
  git init -q -b main "$bare" --bare
  git init -q -b main "$d"
  git -C "$d" remote add origin "$2"
  git -C "$d" config remote.origin.pushurl "$bare"
  mkdir -p "$d/scripts" "$d/hooks" "$d/bin"
  cat >"$d/scripts/lint-branch-name.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s' "$1" | grep -Eq '^(feat|fix|docs)/[a-z0-9]+(-[a-z0-9]+)*$' && exit 0
echo "branch-name: '$1' is not <type>/<short-description>."
exit 1
EOF
  # The stub fails on a WIRING_BAD file. It also fails for each path that wiring.need names and the tree lacks.
  cat >"$d/hooks/check-wiring.sh" <<'EOF'
#!/usr/bin/env bash
[ -f "$CLAUDE_PROJECT_DIR/WIRING_BAD" ] && { echo "wiring is broken"; exit 1; }
if [ -f "$CLAUDE_PROJECT_DIR/wiring.need" ]; then
  while read -r p; do
    [ -e "$CLAUDE_PROJECT_DIR/$p" ] || { echo "  - $p is missing"; bad=1; }
  done <"$CLAUDE_PROJECT_DIR/wiring.need"
  [ -z "${bad:-}" ] || exit 1
fi
exit 0
EOF
  : >"$d/bin/install.sh"
  chmod +x "$d/scripts/lint-branch-name.sh"
  : >"$d/.vale.ini"
  printf 'one\n' >"$d/file.txt"
  git -C "$d" add -A
  git -C "$d" commit -q -m "Start the repo"
  git -C "$d" push -q origin main
  git -C "$d" update-ref refs/remotes/origin/main main
  printf '%s\n' "$d"
}

GH="$(new_repo gh https://github.com/acme/widgets.git)"
FG="$(new_repo fg https://git.grey.ooo/Grey.ooo/widgets.git)"

# run <dir> <script> args...: run a script in <dir>. It sets OUT and RC.
run() {
  local d="$1" s="$2"
  shift 2
  OUT="$(cd "$d" && PATH="$TMP/stubbin:$PATH" "$S/$s" "$@" 2>&1)"
  RC=$?
}
want_rc() {  # <case> <code>
  if [ "$RC" = "$2" ]; then ok; else bad "$1: exit $RC, want $2" "$OUT"; fi
}
want_out() {  # <case> <text>
  if printf '%s' "$OUT" | grep -Fq -- "$2"; then ok; else bad "$1: output lacks '$2'" "$OUT"; fi
}
no_out() {  # <case> <text>
  if printf '%s' "$OUT" | grep -Fq -- "$2"; then bad "$1: output holds '$2'" "$OUT"; else ok; fi
}
head_of() { git -C "$1" rev-parse HEAD; }

# --- the host ----------------------------------------------------------------
host_of() {  # <url>
  local d="$TMP/h"
  rm -rf "$d"
  git init -q -b main "$d"
  git -C "$d" remote add origin "$1"
  (cd "$d" && bash -c '. "$1"; vcs_host' _ "$S/vcs-host.sh")
}
for u in https://github.com/a/b.git git@github.com:a/b.git ssh://git@github.com/a/b.git https://user@github.com/a/b https://GitHub.com/a/b; do
  [ "$(host_of "$u")" = github ] && ok || bad "host: $u is not github"
done
for u in https://git.grey.ooo/a/b.git git@git.grey.ooo:a/b.git ssh://git@git.example.org:2222/a/b.git https://github.com.example.org/a/b.git https://example.com/github.com/b.git; do
  [ "$(host_of "$u")" = forgejo ] && ok || bad "host: $u is not forgejo"
done
parts="$(cd "$GH" && bash -c '. "$1"; vcs_remote_parts' _ "$S/vcs-host.sh")"
[ "$parts" = "github.com acme widgets" ] && ok || bad "remote parts of the github repo: $parts"
parts="$(cd "$FG" && bash -c '. "$1"; vcs_remote_parts' _ "$S/vcs-host.sh")"
[ "$parts" = "git.grey.ooo Grey.ooo widgets" ] && ok || bad "remote parts of the forgejo repo: $parts"

# --- The branches the next sections need -------------------------------------
# The cases of vcs-branch.sh moved to pkg/cli/gitverbs_real_test.go in packages/vcs. The script
# is now a thin wrapper, tested in vcs-bin-wrappers.test.sh.
git -C "$FG" switch -q -c feat/first-change main
git -C "$GH" switch -q -c feat/second-change main

# --- vcs-commit.sh -----------------------------------------------------------
# GH is on feat/second-change. FG is on feat/first-change.
printf 'two\n' >>"$GH/file.txt"
git -C "$GH" add -A
before="$(head_of "$GH")"
run "$GH" vcs-commit.sh -m "Utilize the file"
want_rc "commit prose finding" 65
want_out "commit prose finding" "breaks the prose lint"
want_out "commit prose finding names a re-check" 'lint-prose.sh "<the new commit message>"'
[ "$(head_of "$GH")" = "$before" ] && ok || bad "commit prose finding: a commit happened"
run "$GH" vcs-commit.sh -m "Add a line" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
want_rc "commit attribution" 65
want_out "commit attribution says what to delete" "Delete that line from the commit message"
run "$GH" vcs-commit.sh --no-verify -m "Add a line"
want_rc "commit --no-verify" 64
want_out "commit --no-verify says how to run a hook" "git hook run pre-commit"
run "$GH" vcs-commit.sh -nm "Add a line"
want_rc "commit -nm" 64
run "$GH" vcs-commit.sh -n -m "Add a line"
want_rc "commit -n" 64
want_out "commit -n says how to run a hook" "git hook run pre-commit"
touch "$GH/WIRING_BAD"
run "$GH" vcs-commit.sh -m "Add a line"
want_rc "commit with broken wiring" 1
want_out "commit with broken wiring" "wiring is broken"
want_out "commit with broken wiring names the installer" "bin/install.sh"
want_out "commit with broken wiring names the check" "hooks/check-wiring.sh --ci"
[ "$(head_of "$GH")" = "$before" ] && ok || bad "commit with broken wiring: a commit happened"
rm -f "$GH/WIRING_BAD"
printf '#!/usr/bin/env bash\necho "project check $1 runs"\n[ -f "$PWD/PROJECT_BAD" ] && { echo "project finding"; exit 1; }\nexit 0\n' >"$GH/scripts/vcs-checks.sh"
chmod +x "$GH/scripts/vcs-checks.sh"
touch "$GH/PROJECT_BAD"
run "$GH" vcs-commit.sh -m "Add a line"
want_rc "commit with a failing project check" 1
want_out "commit with a failing project check" "project finding"
want_out "commit with a failing project check names the re-run" "./scripts/vcs-checks.sh commit"
[ "$(head_of "$GH")" = "$before" ] && ok || bad "commit with a failing project check: a commit happened"
rm -f "$GH/PROJECT_BAD"
run "$GH" vcs-commit.sh -m "Add a line"
want_rc "commit ok" 0
want_out "commit ok" "check project: ok"
want_out "commit ok" "host=github"
[ "$(head_of "$GH")" != "$before" ] && ok || bad "commit ok: no commit happened"
# A commit with nothing to commit fails, and the script says to read the output.
run "$GH" vcs-commit.sh -m "Add a line"
want_rc "commit with nothing staged" 1
want_out "commit with nothing staged" "Read the output above"
# A message from a file.
printf 'Utilize the file\n' >"$TMP/msg.txt"
printf 'three\n' >>"$GH/file.txt"
git -C "$GH" add -A
run "$GH" vcs-commit.sh -F "$TMP/msg.txt"
want_rc "commit -F with a finding" 65
# -C <dir>
run "$TMP" vcs-commit.sh -C "$GH" -m "Add a third line"
want_rc "commit -C" 0
# On main.
git -C "$FG" switch -q main
printf 'two\n' >>"$FG/file.txt"
git -C "$FG" add -A
run "$FG" vcs-commit.sh -m "Add a line"
want_rc "commit on main" 1
want_out "commit on main" "would land on main"
git -C "$FG" switch -q feat/first-change
git -C "$FG" switch -q -c wip-thing
run "$FG" vcs-commit.sh -m "Add a line"
want_rc "commit on a bad branch name" 1
want_out "commit on a bad branch name" "check branch-name failed"
git -C "$FG" switch -q feat/first-change
run "$FG" vcs-commit.sh -m "Add a line"
want_rc "commit on forgejo" 0
want_out "commit on forgejo" "host=forgejo"

# --- vcs-push.sh -------------------------------------------------------------
for flag in --force -f --force-with-lease --force-with-lease=x --force-if-includes -uf; do
  run "$GH" vcs-push.sh "$flag" origin feat/second-change
  want_rc "push $flag" 64
done
run "$GH" vcs-push.sh origin +feat/second-change
want_rc "push +refspec" 64
run "$GH" vcs-push.sh --no-verify
want_rc "push --no-verify" 64
touch "$GH/WIRING_BAD"
run "$GH" vcs-push.sh
want_rc "push with broken wiring" 1
rm -f "$GH/WIRING_BAD"
run "$GH" vcs-push.sh
want_rc "push on github" 0
want_out "push on github" "host=github"
want_out "push on github" "gh pr create --head feat/second-change"
want_out "push on github" "https://github.com/acme/widgets/compare/main...feat/second-change?expand=1"
git -C "$TMP/gh.bare" rev-parse --verify -q refs/heads/feat/second-change >/dev/null && ok || bad "push on github: the branch is not on the remote"
run "$FG" vcs-push.sh
want_rc "push on forgejo" 0
want_out "push on forgejo" "host=forgejo"
want_out "push on forgejo" "tools/forgejo/vcs-pr.sh create"
want_out "push on forgejo" "https://git.grey.ooo/Grey.ooo/widgets/compare/main...feat/first-change"
no_out "push on forgejo" "gh pr create"
# A second push has an upstream, so it needs no -u.
printf 'four\n' >>"$FG/file.txt"
git -C "$FG" add -A
run "$FG" vcs-commit.sh -m "Add a fourth line"
want_rc "commit before the second push" 0
run "$FG" vcs-push.sh
want_rc "push with an upstream" 0
# A branch cut from origin/main tracks origin/main. The push must still work, and it must not
# push to main.
git -C "$FG" switch -q -c feat/tracks-main origin/main
printf 'five\n' >>"$FG/file.txt"
git -C "$FG" add -A
run "$FG" vcs-commit.sh -m "Add a fifth line"
want_rc "commit on a branch that tracks main" 0
run "$FG" vcs-push.sh
want_rc "push of a branch that tracks main" 0
git -C "$TMP/fg.bare" rev-parse --verify -q refs/heads/feat/tracks-main >/dev/null && ok || bad "push of a branch that tracks main: the branch is not on the remote"
[ "$(git -C "$TMP/fg.bare" rev-parse refs/heads/main)" = "$(git -C "$FG" rev-parse main)" ] && ok || bad "push of a branch that tracks main: main moved on the remote"
git -C "$FG" switch -q feat/first-change

# --- The state the rebase section needs --------------------------------------
# The cases of vcs-merge.sh moved to pkg/cli/gitverbs_real_test.go in packages/vcs. The script
# is now a thin wrapper, tested in vcs-bin-wrappers.test.sh. The old section left GH on main,
# with main one commit ahead.
git -C "$GH" switch -q main
printf 'main change\n' >"$GH/main.txt"
git -C "$GH" add -A
git -C "$GH" -c core.hooksPath=/dev/null commit -q -m "Change main"
git -C "$GH" update-ref refs/remotes/origin/main main

# --- vcs-rebase.sh -----------------------------------------------------------
git -C "$GH" switch -q -c feat/rebase-me main
printf 'r\n' >"$GH/r.txt"
git -C "$GH" add -A
git -C "$GH" -c core.hooksPath=/dev/null commit -q -m "Add r"
run "$GH" vcs-rebase.sh -i main
want_rc "rebase -i" 64
run "$GH" vcs-rebase.sh --no-verify main
want_rc "rebase --no-verify" 64
run "$GH" vcs-rebase.sh main
want_rc "rebase of an unpushed branch" 0
want_out "rebase of an unpushed branch" "host=github"
git -C "$GH" update-ref refs/remotes/origin/feat/rebase-me HEAD
run "$GH" vcs-rebase.sh main
want_rc "rebase of a pushed branch" 1
want_out "rebase of a pushed branch" "force-push"
want_out "rebase of a pushed branch" "vcs-merge.sh origin/main"
git -C "$GH" switch -q main
run "$GH" vcs-rebase.sh feat/second-change
want_rc "rebase on main" 1

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
