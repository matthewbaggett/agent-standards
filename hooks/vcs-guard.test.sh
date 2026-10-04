#!/usr/bin/env bash
# Table test for vcs-guard.sh. Each row feeds one Bash command to the hook and
# checks the verdict: "deny" when the hook refuses it, "allow" when it says
# nothing. Run it from anywhere:  hooks/vcs-guard.test.sh
#
# The hook reads two files from the consuming project. The test builds two
# scratch projects, so it doesn't depend on this repo's own files:
#
#   | Project | scripts/lint-branch-name.sh | .vale.ini            |
#   |---------|-----------------------------|----------------------|
#   | $FULL   | A stub of the usual rule    | This repo's styles   |
#   | $BARE   | None                        | None                 |
#
# Needs jq, perl, git, and vale. It exits 2 when one is missing, because a
# prose row with no Vale would fail for the wrong reason.
#
# Each row's command is literal text for the hook to read, never for this shell
# to expand, so the single quotes around $(...) are on purpose.
# shellcheck disable=SC2016
set -uo pipefail

for tool in jq perl git vale; do
    command -v "$tool" >/dev/null 2>&1 || { echo "vcs-guard.test: $tool is not installed" >&2; exit 2; }
done

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
HOOK="$HERE/vcs-guard.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Scratch repos: one on main, one on a tool-generated name, one conforming.
for b in main claude/some-slug feature/ok-branch; do
    d="$TMP/$(printf '%s' "$b" | tr / _)"
    git init -q -b "$b" "$d"
done
MAIN="$TMP/main" BAD="$TMP/claude_some-slug" GOOD="$TMP/feature_ok-branch"

# Scratch projects: one with both files, one with neither.
FULL="$TMP/proj-full" BARE="$TMP/proj-bare"
mkdir -p "$FULL/scripts" "$BARE"
printf 'StylesPath = %s/tools/vale/styles\n\n[*.md]\nBasedOnStyles = ASD-STE100, Microsoft\n' "$REPO" >"$FULL/.vale.ini"
cat >"$FULL/scripts/lint-branch-name.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s' "$1" | grep -Eq '^(feature|fix|docs|chore)/[a-z0-9]+(-[a-z0-9]+)*$' && exit 0
echo "branch-name: '$1' is not <type>/<short-description>. Rename it."
exit 1
EOF
chmod +x "$FULL/scripts/lint-branch-name.sh"

printf 'Add the guard hook\n\nThe hook reads the full command.\n' >"$TMP/good.md"
printf 'Add the guard hook\n\nCo-Authored-By: Claude Opus <noreply@anthropic.com>\n' >"$TMP/trailer.md"
printf 'Utilize the new hook; it helps.\n' >"$TMP/bad.txt"
printf 'Add the hook \xe2\x80\x94 it reads the full command.\n' >"$TMP/dash.md"

pass=0 fail=0
PROJECT=$FULL
check() {  # expected, cwd, command
    local got out
    out=$(jq -cn --arg c "$3" --arg d "$2" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if printf '%s' "$out" | grep -q '"permissionDecision":"deny"'; then got=deny; else got=allow; fi
    if [ "$got" = "$1" ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL want=%s got=%s project=%s  %s\n' "$1" "$got" "${PROJECT##*/}" "$3"
        [ -n "$out" ] && printf '     %s\n' "$out"
    fi
}

# tea, never gh
check deny  "$GOOD" 'gh pr view 12'
check deny  "$GOOD" 'cd app && gh run list'
check deny  "$GOOD" 'x=$(gh api repos)'
check allow "$GOOD" 'tea pulls 12 --fields state,ci'
check allow "$GOOD" 'git log --grep gh'

# force-push
check deny  "$GOOD" 'git push --force origin feature/x'
check deny  "$GOOD" 'git push -f'
check deny  "$GOOD" 'git -C agent push --force-with-lease'
check deny  "$GOOD" 'git push origin +feature/x'
check allow "$GOOD" 'git push -u origin feature/fix-thing'
check allow "$GOOD" 'git push --follow-tags'

# hook bypass
check deny  "$GOOD" 'git commit --no-verify -m "Add x"'
check deny  "$GOOD" 'git commit -nm "Add x"'
check deny  "$GOOD" 'git push --no-verify'
check allow "$GOOD" 'git push -n'

# branch
check deny  "$MAIN" 'git commit -m "Add the hook"'
check deny  "$BAD"  'git commit -m "Add the hook"'
check deny  "$GOOD" "git -C $MAIN commit -m 'Add the hook'"
check allow "$GOOD" 'git commit -m "Add the hook"'
check allow "$GOOD" 'git commit --no-edit'

# AI attribution
check deny  "$GOOD" "git commit -F $TMP/trailer.md"
check deny  "$GOOD" 'git commit -m "Add x" -m "Co-Authored-By: Claude <noreply@anthropic.com>"'
check deny  "$GOOD" 'tea pulls create --title "Add x" --description "Body

🤖 Generated with [Claude Code](https://claude.com/claude-code)"'
check allow "$GOOD" "git commit -F $TMP/good.md"

# ASD-STE100
check deny  "$GOOD" "git commit -F $TMP/bad.txt"
check deny  "$GOOD" "git commit -F $TMP/dash.md"
check deny  "$GOOD" 'git commit -m "Utilize the new hook"'
check deny  "$GOOD" "tea pulls create --base main --title 'Add x' --description \"\$(cat $TMP/bad.txt)\""
check deny  "$GOOD" "tea comments add 12 \"\$(cat $TMP/bad.txt)\""
check allow "$GOOD" "tea pulls create --base main --title 'Add the guard hook' --description \"\$(cat $TMP/good.md)\""
check allow "$GOOD" 'tea issues list --state open'

# fj text gets the same checks as tea text
check deny  "$GOOD" "fj issue comment 12 \"\$(cat $TMP/bad.txt)\""
check deny  "$GOOD" 'fj issue comment 12 "Utilize the new hook"'
check deny  "$GOOD" "fj pr comment 12 'Utilize the new hook'"
check deny  "$GOOD" 'fj pr create "Utilize the hook" --base main --body "Add the guard hook"'
check deny  "$GOOD" "fj pr create 'Add x' --base main --body-file $TMP/bad.txt"
check deny  "$GOOD" 'fj issue create "Add x" --body "Utilize the hook"'
check deny  "$GOOD" 'fj pr edit 12 title "Utilize the hook"'
check deny  "$GOOD" 'fj issue edit 12 body "Utilize the hook"'
check deny  "$GOOD" 'fj -H git.grey.ooo issue close 12 --with-msg "Utilize the hook"'
check deny  "$GOOD" 'fj pr create "Add x" --body "Body

🤖 Generated with [Claude Code](https://claude.com/claude-code)"'
check allow "$GOOD" "fj pr create 'Add the guard hook' --base main --body-file $TMP/good.md"
check allow "$GOOD" 'fj issue comment 12 "Add the guard hook"'
check allow "$GOOD" 'fj issue edit 12 labels --add "⏳in-progress"'
check allow "$GOOD" 'fj pr status 12 --wait'
check allow "$GOOD" 'fj issue search --state open'
check deny  "$GOOD" 'cd app && fj pr view 12 && gh pr view 12'

# A direct curl write to git.grey.ooo is refused. A GET, or a write to another host, is not.
F='https://git.grey.ooo/api/v1/repos/Grey.ooo/agent-standards'
check deny  "$GOOD" "curl -X POST $F/issues -d '{\"title\":\"x\"}'"
check deny  "$GOOD" "curl -sS --netrc -X PATCH $F/issues/12 --data @body.json"
check deny  "$GOOD" "curl -XPUT $F/issues/12/labels"
check deny  "$GOOD" "curl --request DELETE $F/issues/comments/9"
check deny  "$GOOD" "curl --request=post $F/issues"
check deny  "$GOOD" "curl -d '{}' $F/issues"
check deny  "$GOOD" "curl -sSd @b.json $F/issues/12/comments"
check deny  "$GOOD" "curl --data-raw x $F/issues"
check deny  "$GOOD" "curl -F 'f=@a.png' $F/issues/12/assets"
check deny  "$GOOD" "curl -T a.png $F/issues/12/assets"
check deny  "$GOOD" "curl --json '{}' $F/issues"
check deny  "$GOOD" "curl $F/issues -X POST"
check deny  "$GOOD" "cd app && curl -X POST $F/issues"
check deny  "$GOOD" "echo hi | curl -X POST -d @- $F/issues"
check deny  "$GOOD" "curl -s $F/issues && curl -X POST $F/issues"
check deny  "$GOOD" "FOO=1 curl -X POST $F/issues"
check deny  "$GOOD" "/usr/bin/curl -X POST $F/issues"
check deny  "$GOOD" "sudo curl -X POST $F/issues"
check deny  "$GOOD" "bash -c \"curl -X POST $F/issues\""
check deny  "$GOOD" "x=\$(curl -X POST $F/issues)"
check deny  "$GOOD" "H=git.grey.ooo; curl -X POST https://\$H/api/v1/repos/a/b/issues"
check deny  "$GOOD" "curl -X POST git.grey.ooo/api/v1/repos/a/b/issues"
check allow "$GOOD" "curl -s $F/issues"
check allow "$GOOD" "curl -sS --netrc -X GET $F/pulls/12"
check allow "$GOOD" "curl -sSL -o /dev/null -w '%{http_code}' $F/issues"
check allow "$GOOD" "curl -G -d state=open $F/issues"
check allow "$GOOD" "curl -G --data-urlencode 'q=a b' $F/issues"
check allow "$GOOD" "curl -X POST https://example.com/hook -d '{}'"
check allow "$GOOD" "curl -F f=@a.png https://uploads.example.com/x"
check allow "$GOOD" "curl -s $F/issues | jq -r '.[].title'"
check allow "$GOOD" "curl -s https://example.com -d x; echo git.grey.ooo"
check allow "$GOOD" "echo 'curl -X POST $F/issues'"
check allow "$GOOD" "git log --grep 'curl -X POST git.grey.ooo'"

# A forgejo script call may not set PATH in the same command. The script's own curl is inside
# its file, so a plain script call stays allowed, whatever it sends.
S=tools/forgejo
check deny  "$GOOD" "PATH=/tmp/fake:\$PATH $S/forgejo-issue.sh create 'Add x'"
check deny  "$GOOD" "PATH=/tmp/fake $S/forgejo-pr.sh comment 12 --body-file b.md"
check deny  "$GOOD" "env PATH=/tmp/fake $S/forgejo-comment.sh add 12 --body-file b.md"
check deny  "$GOOD" "export PATH=/tmp/fake:\$PATH && $S/forgejo-label.sh add 12 bug"
check deny  "$GOOD" "export PATH=/tmp/fake; $S/forgejo-time.sh add 12 5m"
check deny  "$GOOD" "cd x && PATH=/tmp/fake $S/forgejo-milestone.sh list"
check deny  "$GOOD" "forgejo-issue.sh list; PATH=\$PATH:/tmp/fake true"
check deny  "$GOOD" "env -i $S/forgejo-pr.sh status 12"
check deny  "$GOOD" "PATH=/tmp/fake $S/watch-pr.sh 12"
check allow "$GOOD" "$S/forgejo-issue.sh create 'Add the guard hook' --body-file $TMP/good.md"
check allow "$GOOD" ".claude/agent-standards/$S/forgejo-pr.sh status 12"
check allow "$GOOD" "FORGEJO_HOST=git.grey.ooo $S/forgejo-pr.sh status 12"
check allow "$GOOD" "$S/forgejo-comment.sh add 12 --body-file $TMP/good.md && echo \$PATH"
check allow "$GOOD" "PATH=/tmp/x make test"
check allow "$GOOD" "export PATH=/usr/local/bin:\$PATH"
check allow "$GOOD" "env -i FOO=1 make test"

# A project with no branch lint and no .vale.ini: skip those two checks, keep the rest
PROJECT=$BARE
check deny  "$GOOD" "curl -X POST $F/issues -d '{}'"
check deny  "$GOOD" "PATH=/tmp/fake $S/forgejo-issue.sh list"
check allow "$BAD"  'git commit -m "Add the hook"'
check allow "$GOOD" "git commit -F $TMP/bad.txt"
check allow "$GOOD" "tea comments add 12 \"\$(cat $TMP/bad.txt)\""
check allow "$GOOD" "fj issue comment 12 \"\$(cat $TMP/bad.txt)\""
check deny  "$MAIN" 'git commit -m "Add the hook"'
check deny  "$GOOD" "git commit -F $TMP/trailer.md"
check deny  "$GOOD" 'gh pr view 12'
check deny  "$GOOD" 'git push --force'

# The wiring must hold before a commit or a push. $WIRED imports this repo as its
# .claude/agent-standards and installs it with bin/install.sh.
WIRED="$TMP/proj-wired"
mkdir -p "$WIRED/.claude"
ln -s "$REPO" "$WIRED/.claude/agent-standards"
printf '[submodule ".claude/agent-standards"]\n\tpath = .claude/agent-standards\n' >"$WIRED/.gitmodules"
printf '@.claude/agent-standards/CLAUDE.md\n\n## Quality gate\n\n| Check | Command |\n|---|---|\n| test | make test |\n' >"$WIRED/CLAUDE.md"
PROJECT=$WIRED
check deny  "$GOOD" 'git commit -m "Add the hook"'       # nothing is installed yet
check deny  "$GOOD" 'git push -u origin feature/ok-branch'
check allow "$GOOD" 'git status'
bash "$REPO/bin/install.sh" "$WIRED" >/dev/null
check allow "$GOOD" 'git commit -m "Add the hook"'
check allow "$GOOD" 'git push -u origin feature/ok-branch'
rm "$WIRED/.claude/agent-standards.stamp"                # a bump with no install run since
check deny  "$GOOD" 'git commit -m "Add the hook"'
check deny  "$GOOD" 'git -C agent push origin feature/x'
check allow "$GOOD" 'git log --oneline'
AGENT_STANDARDS_WIRING_GUARD=off check allow "$GOOD" 'git commit -m "Add the hook"'

# The guard checks the tree the command acts on, not only $CLAUDE_PROJECT_DIR. A background
# worker runs in its own worktree, but the variable can name another checkout. $WIRED is stale
# here (its stamp is gone). $TREE_OK and $TREE_STALE are git trees with their own install.
make_tree() {  # $1 = path
    git init -q -b feature/ok-tree "$1"
    mkdir -p "$1/.claude" "$1/sub"
    ln -s "$REPO" "$1/.claude/agent-standards"
    cp "$WIRED/.gitmodules" "$WIRED/CLAUDE.md" "$1/"
    bash "$REPO/bin/install.sh" "$1" >/dev/null
}
TREE_OK="$TMP/tree-ok" TREE_STALE="$TMP/tree-stale"
make_tree "$TREE_OK"
make_tree "$TREE_STALE"
rm "$TREE_STALE/.claude/agent-standards.stamp"
check allow "$TREE_OK" 'git commit -m "Add the hook"'       # its own tree is clean, the project is not
check allow "$TREE_OK/sub" 'git commit -m "Add the hook"'   # a subdirectory counts as the same tree
check allow "$GOOD" "git -C $TREE_OK commit -m \"Add the hook\""
bash "$REPO/bin/install.sh" "$WIRED" >/dev/null             # now the project is clean
check deny  "$TREE_STALE" 'git commit -m "Add the hook"'    # its own tree is stale, the project is not
check deny  "$TREE_STALE" 'git push -u origin feature/ok-tree'
check deny  "$GOOD" "git -C $TREE_STALE commit -m \"Add the hook\""
check allow "$GOOD" 'git commit -m "Add the hook"'          # no check-wiring.sh here: the project rules

# A linked worktree session: CLAUDE_PROJECT_DIR names the main checkout, but the guard checks
# the worktree. $WT_MAIN is a committed tree. Each worktree below adds from that commit.
WT_MAIN="$TMP/wt-main"
make_tree "$WT_MAIN"
git -C "$WT_MAIN" add -A
git -C "$WT_MAIN" -c user.name=t -c user.email=t@example.test commit -q -m "Add the wiring"
rm "$WT_MAIN/.claude/agent-standards.stamp"                 # the main checkout has a stale stamp
WT_OK="$TMP/wt-ok" WT_STALE="$TMP/wt-stale"
git -C "$WT_MAIN" worktree add -q -b feature/wt-ok "$WT_OK"
git -C "$WT_MAIN" worktree add -q -b feature/wt-stale "$WT_STALE"
PROJECT=$WT_MAIN
check deny  "$WT_MAIN" 'git commit -m "Add the hook"'        # the main checkout is stale
bash "$REPO/bin/install.sh" "$WT_OK" >/dev/null             # the worktree is fixed, main is not
rm -f "$WT_STALE/.claude/agent-standards.stamp"             # this worktree is stale
check allow "$WT_OK" 'git commit -m "Add the hook"'         # worktree correct, main stale: allowed
check allow "$WT_OK" 'git push -u origin feature/wt-ok'
check deny  "$WT_STALE" 'git commit -m "Add the hook"'      # worktree stale: still denied
check deny  "$WT_STALE" 'git push -u origin feature/wt-stale'
bash "$REPO/bin/install.sh" "$WT_MAIN" >/dev/null           # now main is correct, and the stale worktree is not
check deny  "$WT_STALE" 'git commit -m "Add the hook"'      # a correct main must not hide a stale worktree
rm "$WT_MAIN/.claude/agent-standards.stamp"                 # main is stale again, for the script rows
if (cd "$WT_OK" && CLAUDE_PROJECT_DIR=$WT_MAIN bash "$REPO/hooks/check-wiring.sh" --ci >/dev/null 2>&1); then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL check-wiring.sh --ci in a worktree read CLAUDE_PROJECT_DIR"
fi
if (cd "$WT_STALE" && CLAUDE_PROJECT_DIR=$WT_MAIN bash "$REPO/hooks/check-wiring.sh" --ci >/dev/null 2>&1); then
    fail=$((fail + 1)); echo "FAIL check-wiring.sh --ci in a stale worktree passed"
else
    pass=$((pass + 1))
fi

# A worktree with no check-wiring.sh of its own (an empty submodule) must not fall back to
# CLAUDE_PROJECT_DIR. That names the main checkout, and here the main checkout is stale.
WT_MAIN2="$TMP/wt-main2"
make_tree "$WT_MAIN2"
git -C "$WT_MAIN2" add CLAUDE.md .gitmodules
git -C "$WT_MAIN2" -c user.name=t -c user.email=t@example.test commit -q -m "Add the import"
rm "$WT_MAIN2/.claude/agent-standards.stamp"
WT_EMPTY="$TMP/wt-empty"
git -C "$WT_MAIN2" worktree add -q -b feature/wt-empty "$WT_EMPTY"
PROJECT=$WT_MAIN2
check deny  "$WT_MAIN2" 'git commit -m "Add the hook"'
check allow "$WT_EMPTY" 'git commit -m "Add the hook"'
PROJECT=$WIRED

# The refusal names the directory it checked.
reason() {  # cwd, command
    jq -cn --arg c "$2" --arg d "$1" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | CLAUDE_PROJECT_DIR=$PROJECT "$HOOK"
}
if reason "$TREE_STALE" 'git commit -m "Add the hook"' | grep -q "Checked: .*/tree-stale "; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL the refusal does not name the stale tree"
fi
rm "$WIRED/.claude/agent-standards.stamp"
if reason "$GOOD" 'git commit -m "Add the hook"' | grep -q "Checked: .*/proj-wired "; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL the refusal does not name CLAUDE_PROJECT_DIR"
fi

# fails open on junk
out=$(printf 'not json' | "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL junk input"; fi

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
