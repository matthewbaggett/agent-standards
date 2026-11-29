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
# A pipeline run of check-wiring.sh --ci only warns on drift. These cases test the local mode.
unset GITHUB_ACTIONS GITHUB_BASE_REF CI

for tool in jq perl git vale; do
    command -v "$tool" >/dev/null 2>&1 || { echo "vcs-guard.test: $tool is not installed" >&2; exit 2; }
done

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
HOOK="$HERE/vcs-guard.sh"
TMP=$(mktemp -d)

# Each prose row runs alex through tools/alex/run-alex.sh. This scope lets the first call probe
# Docker and start one container. Every later call reuses both. The trap stops the container on
# every exit path, and it comes before the first alex call. The owner file names this shell, so
# a later run can sweep the container if every other cleanup fails.
export ALEX_PROBE_CACHE="$TMP/alex-probe"
echo $$ >"$ALEX_PROBE_CACHE--owner"
cleanup() {
    "$HERE/../tools/alex/run-alex.sh" --stop >/dev/null 2>&1 || true
    rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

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
# Rows run in parallel. check and check_bare start the row in a background job and return. A job
# writes its failure text to a file and its failure count to a second file. settle waits for every
# job, then adds the counts in row order, so the output reads the same as a serial run. A row that
# reads state another statement changes must run after settle, and the statement that changes the
# state must run after settle too. Every such statement below has a settle in front of it.
RES="$TMP/rows"
mkdir -p "$RES"
ROWS=0
JOBS=${VCS_GUARD_TEST_JOBS:-8}
# The job counts its own failures in its own copy of fail, on purpose. settle reads the file.
# shellcheck disable=SC2030,SC2031
async() {  # function name, then its arguments
    local n
    while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.02; done
    ROWS=$((ROWS + 1))
    n=$(printf '%s/%05d' "$RES" "$ROWS")
    ( fail=0; "$@" >"$n.out" 2>&1; echo "$fail" >"$n.rc" ) &
}
# shellcheck disable=SC2031
settle() {
    local i n
    wait
    i=1
    while [ "$i" -le "$ROWS" ]; do
        n=$(printf '%s/%05d' "$RES" "$i")
        if [ "$(cat "$n.rc")" -eq 0 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); cat "$n.out"; fi
        rm -f "$n.rc" "$n.out"
        i=$((i + 1))
    done
    ROWS=0
}
check() { async _check "$@"; }
check_bare() { async _check_bare "$@"; }

_check() {  # expected, cwd, command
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

# The table below tests each rule with the bare-git refusal off, so a row for the branch rule or
# the message rule reaches that rule. The next block turns the refusal on (issue 364).
export AGENT_STANDARDS_BARE_GIT=allow

# check_bare <want> <cwd> <command> [<text the refusal must hold>]: the bare-git refusal is on.
_check_bare() {
    local got out
    out=$(jq -cn --arg c "$3" --arg d "$2" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | AGENT_STANDARDS_BARE_GIT=deny CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if printf '%s' "$out" | grep -q '"permissionDecision":"deny"'; then got=deny; else got=allow; fi
    if [ "$got" != "$1" ]; then
        fail=$((fail + 1))
        printf 'FAIL bare want=%s got=%s  %s\n' "$1" "$got" "$3"
    elif [ -n "${4:-}" ] && ! printf '%s' "$out" | grep -Fq -- "$4"; then
        fail=$((fail + 1))
        printf 'FAIL bare: the refusal lacks %s  %s\n     %s\n' "$4" "$3" "$out"
    else
        pass=$((pass + 1))
    fi
}

# A bare write command of git is refused, and the refusal names the matching script.
check_bare deny  "$GOOD" 'git commit -m "Add the hook"' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'git commit' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'git -C /tmp/x commit -m "Add the hook"' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'git -c user.name=x commit --amend --no-edit' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'cd app && git commit -m "Add x"' 'must run alone'
check_bare deny  "$GOOD" 'bash -c "git commit -m x"' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'x=$(git commit -m x)' 'vcs git [-C <dir>] commit'
check_bare deny  "$GOOD" 'git push' 'vcs git [-C <dir>] push'
check_bare deny  "$GOOD" 'git push -u origin feature/x' 'vcs git [-C <dir>] push'
check_bare deny  "$GOOD" 'git merge origin/main' 'vcs git [-C <dir>] merge'
check_bare deny  "$GOOD" 'git rebase origin/main' 'vcs git [-C <dir>] rebase'
check_bare deny  "$GOOD" 'git branch feature/new' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git branch -d feature/old' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git branch -D feature/old' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git branch -m feature/old feature/new' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git branch --set-upstream-to=origin/main' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git branch -vv -d feature/old' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git switch -c feature/new' 'vcs git [-C <dir>] branch'
check_bare deny  "$GOOD" 'git checkout -b feature/new origin/main' 'vcs git [-C <dir>] branch'
# A force flag and a bypass flag keep their own refusals, which name the flag.
check_bare deny  "$GOOD" 'git push --force origin x' 'Force-push'
check_bare deny  "$GOOD" 'git commit --no-verify -m x' '--no-verify'
# A chain keeps its own refusal too.
check_bare deny  "$GOOD" 'git add -A && git commit -m "Add x"' 'must run alone'

# --- the direct vcs binary gets the same checks as the scripts ---------------
# A real `vcs git <verb>` call is the checked form, so the bare-git refusal lets it pass.
check_bare allow "$GOOD" 'vcs git commit -m "Add the hook"'
check_bare allow "$GOOD" 'vcs git -C /tmp/x commit -m "Add the hook"'
check_bare allow "$GOOD" 'vcs git push'
check_bare allow "$GOOD" 'vcs git merge origin/main'
check_bare allow "$GOOD" 'vcs git rebase origin/main'
check_bare allow "$GOOD" 'vcs git branch create feature/new'
# Read verbs pass.
check_bare allow "$GOOD" 'vcs pr list'
check_bare allow "$GOOD" 'vcs pr status 12'
check_bare allow "$GOOD" 'vcs issue list'
check_bare allow "$GOOD" 'vcs issue view 12'
check_bare allow "$GOOD" 'vcs ci runs --branch main'
check_bare allow "$GOOD" 'vcs comment list 12'
check_bare allow "$GOOD" 'vcs label list'
check_bare allow "$GOOD" 'vcs milestone list'
check_bare allow "$GOOD" 'vcs time list 12'
# A bare git write still names the vcs command first, and a gh call too.
check_bare deny  "$GOOD" 'bash -c "git push"' 'vcs git [-C <dir>] push'
check_bare deny  "$GOOD" 'gh pr view 1' 'vcs <noun> <verb>'
# The read-only commands stay open.
check_bare allow "$GOOD" 'git status'
check_bare allow "$GOOD" 'git status --short && git log --oneline -5'
check_bare allow "$GOOD" 'git diff origin/main...HEAD'
check_bare allow "$GOOD" 'git show HEAD:README.md'
check_bare allow "$GOOD" 'git fetch origin main'
check_bare allow "$GOOD" 'git log --grep "git push"'
check_bare allow "$GOOD" 'git branch'
check_bare allow "$GOOD" 'git branch -vv'
check_bare allow "$GOOD" 'git branch -a'
check_bare allow "$GOOD" 'git branch -r --list "origin/*"'
check_bare allow "$GOOD" 'git branch --show-current'
check_bare allow "$GOOD" 'git branch --contains HEAD'
check_bare allow "$GOOD" 'git branch --merged origin/main'
check_bare allow "$GOOD" 'git switch main'
check_bare allow "$GOOD" 'git checkout main'
check_bare allow "$GOOD" 'git merge-base origin/main HEAD'
check_bare allow "$GOOD" 'git add -A'
check_bare allow "$GOOD" 'git stash list'
check_bare allow "$GOOD" 'git worktree list'
# Text that only names a write command is not a command.
check_bare allow "$GOOD" 'echo "run git commit and git push later"'
check_bare allow "$GOOD" 'grep -rn "git push" docs/'
check_bare allow "$GOOD" "cat <<'EOF'
git commit -m x
EOF"
# The scripts run git inside their own files, so a call of one passes.
check_bare allow "$GOOD" 'tools/forgejo/vcs-commit.sh -m "Add the hook"'
check_bare allow "$GOOD" 'bin/vcs-push.sh'
check_bare allow "$GOOD" '.claude/agent-standards/tools/forgejo/vcs-merge.sh origin/main'
check_bare allow "$GOOD" 'tools/forgejo/vcs-branch.sh create feat/x'
check_bare allow "$GOOD" 'tools/forgejo/vcs-rebase.sh origin/main'
# The off switch.
out=$(jq -cn --arg c 'git push' --arg d "$GOOD" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | AGENT_STANDARDS_BARE_GIT=allow CLAUDE_PROJECT_DIR=$FULL "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL AGENT_STANDARDS_BARE_GIT=allow does not turn the refusal off"; fi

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

# A commit runs alone (issue 363). Any other step in the same command is refused.
check deny  "$GOOD" 'git commit -m "Add x" && git push'
check deny  "$GOOD" 'git add -A && git commit -m "Add x"'
check deny  "$GOOD" 'git commit -m "Add x"; git push'
check deny  "$GOOD" 'git commit -m "Add x" || echo failed'
check deny  "$GOOD" 'git commit -m "Add x" | tail -5'
check deny  "$GOOD" 'git commit -m "Add x" 2>&1 | tail -5'
check deny  "$GOOD" 'echo start && git -C /tmp/x commit -m "Add x"'
check deny  "$GOOD" 'sed -i x file && git commit -m "Add x" && git push'
check deny  "$GOOD" 'git commit -m "Add x"
git push'
check deny  "$GOOD" 'tools/forgejo/vcs-commit.sh -m "Add x" && git push'
check deny  "$GOOD" 'git status && vcs-commit.sh -m "Add x"'
check allow "$GOOD" 'git commit -m "Add x and y && z | w"'
check allow "$GOOD" 'git commit -m "Add x" 2>&1'
check allow "$GOOD" 'git commit -m "Add x" > /dev/null 2>&1'
check allow "$GOOD" 'git -C /tmp/x commit -m "Add x"'
check allow "$GOOD" 'git commit -m "$(date +%F) Add x"'
check allow "$GOOD" 'git commit -F - <<'"'EOF'"'
Add the guard hook; it && runs.
EOF'
check allow "$GOOD" 'git commit -m "$(cat <<'"'EOF'"'
Add the guard hook
EOF
)"'
check allow "$GOOD" 'git add -A && git status'
check allow "$GOOD" 'git status && git push -u origin feature/x'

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
check deny  "$GOOD" "tea pulls create --base main --title 'Add the guard hook' --description \"\$(cat $TMP/good.md)\""  # clean text, still a direct write
check allow "$GOOD" 'tea issues list --state open'

# tea text with no script behind it keeps the text lint: a review comment
check deny  "$GOOD" 'tea pulls reject 12 "Utilize the new hook"'
check deny  "$GOOD" "tea pulls approve 12 \"\$(cat $TMP/bad.txt)\""
check deny  "$GOOD" 'tea pulls approve 12 "Add x

🤖 Generated with [Claude Code](https://claude.com/claude-code)"'
check allow "$GOOD" 'tea pulls approve 12 "Add the guard hook"'
check allow "$GOOD" 'tea pulls reject 12 "Add the guard hook"'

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
check deny  "$GOOD" "fj pr create 'Add the guard hook' --base main --body-file $TMP/good.md"  # clean text, still a direct write
check deny  "$GOOD" 'fj issue comment 12 "Add the guard hook"'
check deny  "$GOOD" 'fj issue edit 12 labels --add "⏳in-progress"'
check allow "$GOOD" 'fj pr status 12 --wait'
check allow "$GOOD" 'fj issue search --state open'
check deny  "$GOOD" 'cd app && fj pr view 12 && gh pr view 12'

# A direct curl write to git.grey.ooo is refused. A GET, or a write to another host, is not.
F='https://git.grey.ooo/api/v1/repos/Grey.ooo/agent-standards'
check deny  "$GOOD" "curl -X POST $F/issues -d '{\"title\":\"x\"}'"
check deny  "$GOOD" "curl -sS --netrc -X PATCH $F/issues/12 --data @body.json"
check deny  "$GOOD" "curl -XPUT $F/issues/12/labels"
check deny  "$GOOD" "curl -XPUT $F/actions/secrets/KEY -d @v.json"
check deny  "$GOOD" "curl --netrc -X PUT --upload-file a.zip https://git.grey.ooo/api/packages/Grey.ooo/generic/x/1/a.zip"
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
check deny  "$GOOD" "PATH=/tmp/fake $S/vcs-pr.sh comment 12 --body-file b.md"
check deny  "$GOOD" "PATH=/tmp/fake bin/vcs-issue.sh create 'Add x'"
check deny  "$GOOD" "env PATH=/tmp/fake $S/vcs-commit.sh -m 'Add x'"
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

# A direct tea or fj write to an issue or a pull request is refused, and the refusal names the
# script. Every read passes. So does each write that no script covers yet (issue 240).
says() {  # cwd, command, text the refusal must hold
    local out
    out=$(jq -cn --arg c "$2" --arg d "$1" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if printf '%s' "$out" | grep -q '"permissionDecision":"deny"' && printf '%s' "$out" | grep -qF -- "$3"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); printf 'FAIL the refusal of %s lacks: %s\n     %s\n' "$2" "$3" "$out"
    fi
}

# tea: issues
check deny  "$GOOD" 'tea issues create --title "Add x" --description "Body"'
check deny  "$GOOD" 'tea issue c --title "Add x"'
check deny  "$GOOD" 'tea i create -t "Add x"'
check deny  "$GOOD" 'tea issues edit 12 --add-labels bug'
check deny  "$GOOD" 'tea issues e 12 -t "Add x"'
check deny  "$GOOD" 'tea issues close 12'
check deny  "$GOOD" 'tea issues -r Grey.ooo/agent-standards create --title "Add x"'
check deny  "$GOOD" 'tea --debug issues create --title "Add x"'
# tea: pull requests
check deny  "$GOOD" 'tea pulls create --title "Add x" --base main'
check deny  "$GOOD" 'tea pr c --title "Add x"'
check deny  "$GOOD" 'tea pull create --title "Add x"'
check deny  "$GOOD" 'tea pulls edit 12 --title "Add x"'
check deny  "$GOOD" 'tea pulls close 12'
check deny  "$GOOD" 'tea pulls merge 12 --style merge'
check deny  "$GOOD" 'tea pr m 12'
# tea: comments, labels, milestones, time
check deny  "$GOOD" 'tea comment 12 "Add x"'
check deny  "$GOOD" 'tea comments add 12 "Add x"'
check deny  "$GOOD" 'tea comments 12 "Add x"'
check deny  "$GOOD" 'tea c a 12 "Add x"'
check deny  "$GOOD" 'tea comments edit 9 "Add x"'
check deny  "$GOOD" 'tea comments delete 9'
check deny  "$GOOD" 'tea comments rm 9'
check deny  "$GOOD" 'tea labels create "⏳in-progress" --color FBCA04'
check deny  "$GOOD" 'tea label update 3 --name x'
check deny  "$GOOD" 'tea milestones create --title v1'
check deny  "$GOOD" 'tea ms c --title v1'
check deny  "$GOOD" 'tea milestones issues add v1 12'
check deny  "$GOOD" 'tea ms i remove v1 12'
check deny  "$GOOD" 'tea times add 12 1h'
check deny  "$GOOD" "tea t a '#12' 30m"
# tea api: a write to the tracker
check deny  "$GOOD" 'tea api -X POST repos/{owner}/{repo}/issues -f title=x'
check deny  "$GOOD" 'tea api repos/{owner}/{repo}/issues -f title=x'
check deny  "$GOOD" 'tea api -d @body.json repos/{owner}/{repo}/issues/12/comments'
check deny  "$GOOD" 'tea api --method PATCH repos/{owner}/{repo}/issues/12 -F state=closed'
check deny  "$GOOD" 'tea api -XDELETE repos/{owner}/{repo}/issues/comments/9'
check deny  "$GOOD" 'tea api -X PUT repos/{owner}/{repo}/issues/12/labels -d "{}"'
check deny  "$GOOD" 'tea api -X POST /repos/{owner}/{repo}/pulls -d @b.json'
check deny  "$GOOD" 'tea api -X POST repos/{owner}/{repo}/milestones -f title=v1'
check deny  "$GOOD" 'tea api -X POST repos/{owner}/{repo}/issues/12/times -f time=60'
check deny  "$GOOD" 'tea api -X PUT repos/{owner}/{repo}/actions/secrets/KEY -d @v.json'
check deny  "$GOOD" 'tea api -X DELETE repos/{owner}/{repo}/actions/secrets/KEY'
# fj
check deny  "$GOOD" 'fj issue create "Add x" --body "Body"'
check deny  "$GOOD" 'fj issue comment 12 "Add x"'
check deny  "$GOOD" 'fj issue close 12'
check deny  "$GOOD" 'fj issue edit 12 title "Add x"'
check deny  "$GOOD" 'fj issue edit 12 body "Add x"'
check deny  "$GOOD" 'fj issue edit 12 labels --add bug'
check deny  "$GOOD" 'fj issue edit 12 comment 1 "Add x"'
check deny  "$GOOD" 'fj pr create "Add x" --base main --body "Body"'
check deny  "$GOOD" 'fj pr comment 12 "Add x"'
check deny  "$GOOD" 'fj pr close 12'
check deny  "$GOOD" 'fj pr merge 12 --method squash'
check deny  "$GOOD" 'fj pr edit 12 title "Add x"'
check deny  "$GOOD" 'fj pr edit title "Add x"'
check deny  "$GOOD" 'fj pr edit 12 body "Add x"'
check deny  "$GOOD" 'fj pr edit 12 labels --add bug'
check deny  "$GOOD" 'fj repo labels create "x" --color FBCA04'
check deny  "$GOOD" 'fj repo labels Grey.ooo/agent-standards edit x --color FBCA04'
check deny  "$GOOD" 'fj -H git.grey.ooo issue close 12'
check deny  "$GOOD" 'fj -C /tmp/x pr merge 12'
check deny  "$GOOD" 'fj --style minimal pr close 12'
# where the command sits
check deny  "$GOOD" 'cd app && tea issues create --title "Add x"'
check deny  "$GOOD" 'echo hi | fj pr comment 12 "Add x"'
check deny  "$GOOD" 'sudo tea issues close 12'
check deny  "$GOOD" 'FOO=1 fj issue close 12'
check deny  "$GOOD" '/opt/homebrew/bin/tea issues close 12'
check deny  "$GOOD" 'bash -c "tea issues close 12"'
check deny  "$GOOD" 'x=$(fj pr merge 12)'
check deny  "$GOOD" 'git status; fj issue close 12'
check deny  "$GOOD" 'for n in 1 2; do fj issue close $n; done'
check deny  "$GOOD" 'if fj pr merge 12; then echo ok; fi'
check deny  "$GOOD" 'while true; do tea issues close 12; done'
check deny  "$GOOD" "for n in 1 2; do curl -X POST $F/issues; done"
# the refusal names the script
says "$GOOD" 'tea issues create --title "Add x"' 'vcs issue create'
says "$GOOD" 'tea issues edit 12 --add-labels bug' 'vcs issue edit'
says "$GOOD" 'tea issues close 12' '--state closed'
says "$GOOD" 'tea pulls create --title "Add x"' 'vcs pr create'
says "$GOOD" 'tea pulls merge 12' 'vcs pr merge'
says "$GOOD" 'tea pulls edit 12 --title x' 'vcs pr ready'
says "$GOOD" 'tea comment 12 "Add x"' 'vcs comment add'
says "$GOOD" 'tea comments delete 9' 'vcs comment delete'
says "$GOOD" 'tea labels create x' 'vcs label create'
says "$GOOD" 'tea milestones create --title v1' 'vcs milestone create'
says "$GOOD" 'tea milestones issues add v1 12' 'vcs issue edit'
says "$GOOD" 'tea times add 12 1h' 'vcs time add'
says "$GOOD" 'tea api -X POST repos/{owner}/{repo}/issues/12/comments -f body=x' 'vcs comment'
says "$GOOD" 'tea api -X PUT repos/{owner}/{repo}/issues/12/labels -d {}' 'vcs label'
says "$GOOD" 'tea api -X PUT repos/{owner}/{repo}/actions/secrets/KEY -d @v.json' 'vcs secret set'
says "$GOOD" 'curl --netrc -X PUT --upload-file a.zip https://git.grey.ooo/api/packages/Grey.ooo/generic/x/1/a.zip' 'vcs package upload'
says "$GOOD" 'fj issue comment 12 "Add x"' 'vcs comment add'
says "$GOOD" 'fj pr create "Add x"' 'vcs pr create'
says "$GOOD" 'fj pr merge 12' 'vcs pr merge'
says "$GOOD" 'fj issue edit 12 labels --add bug' 'vcs issue edit'
says "$GOOD" 'fj pr edit 12 comment 1 "x"' 'vcs comment edit'
says "$GOOD" 'fj repo labels create x' 'vcs label create'
says "$GOOD" 'fj pr close 12' 'A read stays allowed'

# The direct vcs binary: each check that fires for vcs-commit.sh and the other scripts fires here.
check deny  "$MAIN" 'vcs git commit -m "Add x"'
check deny  "$BAD"  'vcs git commit -m "Add x"'
check allow "$GOOD" 'vcs git commit -m "Add the hook"'
check allow "$GOOD" 'vcs git -C /tmp/x commit -m "Add the hook"'
check allow "$GOOD" 'bin/vcs git commit -m "Add the hook"'
check deny  "$GOOD" 'vcs git commit --no-verify -m "Add x"'
check deny  "$GOOD" 'vcs git push --no-verify'
check deny  "$GOOD" 'vcs git push --force origin feature/x'
check deny  "$GOOD" 'vcs git push -f'
check deny  "$GOOD" 'vcs git push origin +feature/x'
check allow "$GOOD" 'vcs git push -u origin feature/x'
check deny  "$GOOD" 'vcs git commit -m "Add x" && vcs git push'
check deny  "$GOOD" 'vcs git add -A && vcs git commit -m "Add x"'
check deny  "$GOOD" 'vcs git commit -m "Add x"; vcs pr ready 12'
check deny  "$GOOD" 'vcs git commit -m "Add x

Co-Authored-By: Claude Opus <noreply@anthropic.com>"'
check deny  "$GOOD" 'vcs git commit -m "Utilize the hook; it helps."'
check deny  "$GOOD" "vcs git commit -F $TMP/trailer.md"
check allow "$GOOD" "vcs git commit -F $TMP/good.md"
check deny  "$GOOD" 'PATH=/tmp/fake vcs git commit -m "Add x"'
check deny  "$GOOD" 'env -i vcs pr create "Add x" --head feature/x --body-file b.md'
check allow "$GOOD" 'echo vcs git commit and vcs pr create'
# A pull request, an issue, a comment, a label, and a milestone: the text gets the prose lint.
check allow "$GOOD" "vcs issue create 'Add the guard hook' --body-file $TMP/good.md"
check deny  "$GOOD" "vcs issue create 'Utilize the hook' --body-file $TMP/good.md"
check deny  "$GOOD" "vcs issue create 'Add the guard hook' --body-file $TMP/bad.txt"
check deny  "$GOOD" "vcs issue create 'Add the guard hook' --body-file $TMP/trailer.md"
check deny  "$GOOD" "vcs issue create 'Add the guard hook' --body-file $TMP/dash.md"
check allow "$GOOD" "vcs issue create 'Add the guard hook' --body 'The hook reads the full command.'"
check deny  "$GOOD" "vcs issue create 'Add the guard hook' --body 'Utilize the new hook; it helps.'"
check deny  "$GOOD" "vcs issue create 'Add the guard hook' --body 'Done.

Generated with Claude Code'"
check allow "$GOOD" "vcs issue edit 12 --title 'Add the guard hook' --state closed --add-label bug"
check deny  "$GOOD" "vcs issue edit 12 --title 'Utilize the hook'"
check allow "$GOOD" "vcs pr create 'Add the guard hook' --head feature/x --body-file $TMP/good.md --draft"
check deny  "$GOOD" "vcs pr create 'Utilize the hook' --head feature/x --body-file $TMP/good.md"
check deny  "$GOOD" "vcs pr create 'Add the guard hook' --head feature/x --body-file $TMP/bad.txt"
check deny  "$GOOD" "vcs pr create 'Add the guard hook' --head feature/x --body 'Co-Authored-By: Claude <noreply@anthropic.com>'"
check allow "$GOOD" "vcs pr create 'WIP: Add the guard hook' --head feature/x --body-file $TMP/good.md"
check allow "$GOOD" "vcs pr edit 12 --title 'Add the guard hook'"
check deny  "$GOOD" "vcs pr edit 12 --title 'Utilize the hook'"
check allow "$GOOD" 'vcs pr ready 12'
check allow "$GOOD" 'vcs pr merge 12 --method squash --delete-branch'
check allow "$GOOD" 'vcs pr close 12'
check allow "$GOOD" "vcs comment add 12 --body-file $TMP/good.md"
check deny  "$GOOD" "vcs comment add 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" "vcs comment add 12 --body 'Utilize the new hook; it helps.'"
check allow "$GOOD" "vcs comment add 12 --body 'Fixed in the pull request.'"
check deny  "$GOOD" "vcs comment edit 501 --body-file $TMP/trailer.md"
check allow "$GOOD" 'vcs label create ci 5319e7 --desc "Build and test"'
check deny  "$GOOD" "vcs label create ci 5319e7 --desc 'Utilize the label'"
check allow "$GOOD" "vcs milestone create 'Add the hook' --desc 'The hook reads the full command.'"
check deny  "$GOOD" "vcs milestone create 'Utilize the hook'"
check allow "$GOOD" 'vcs time add 12 1h30m'
check allow "$GOOD" 'vcs attach 12 shot.png --comment'

# Reads pass
check allow "$GOOD" 'tea issues list --state open'
check allow "$GOOD" 'tea issues ls -L bug'
check allow "$GOOD" 'tea issues 240 --comments'
check allow "$GOOD" 'tea issues --fields index,title'
check allow "$GOOD" 'tea pulls list --fields index,state'
check allow "$GOOD" 'tea pulls 12 --fields state,ci'
check allow "$GOOD" 'tea pulls checkout 12'
check allow "$GOOD" 'tea comments list 12'
check allow "$GOOD" 'tea comments ls 12 -o json'
check allow "$GOOD" 'tea labels list'
check allow "$GOOD" 'tea milestones list --state all'
check allow "$GOOD" 'tea milestones issues v1'
check allow "$GOOD" 'tea times list "#12"'
check allow "$GOOD" "tea times '#12' --total"
check allow "$GOOD" 'tea times --mine --total'
check allow "$GOOD" 'tea api repos/{owner}/{repo}/issues/12'
check allow "$GOOD" 'tea api -X GET repos/{owner}/{repo}/pulls/12'
check allow "$GOOD" 'tea api -i repos/{owner}/{repo}/branch_protections'
check allow "$GOOD" "tea api 'repos/{owner}/{repo}/issues?state=open' | jq length"
check allow "$GOOD" 'tea api --method GET repos/{owner}/{repo}/actions/runs'
check allow "$GOOD" 'tea api repos/{owner}/{repo}/actions/secrets'
check allow "$GOOD" 'tea whoami'
check allow "$GOOD" 'tea login list'
check allow "$GOOD" 'fj pr status 12'
check allow "$GOOD" 'fj pr status 12 --wait'
check allow "$GOOD" 'fj pr view 12 body'
check allow "$GOOD" 'fj pr search --state open'
check allow "$GOOD" 'fj issue view 12 comments'
check allow "$GOOD" 'fj issue search "guard"'
check allow "$GOOD" 'fj pr review list 12'
check allow "$GOOD" 'fj repo labels view'
check allow "$GOOD" 'fj repo view'
check allow "$GOOD" 'fj -H git.grey.ooo pr status 12'
check allow "$GOOD" 'fj auth list'
check allow "$GOOD" 'fj actions tasks'

# Writes that no script covers yet pass. The list is in VCS.md § Direct tea and fj writes.
check allow "$GOOD" 'tea actions workflows dispatch ci.yml --ref main'
check allow "$GOOD" 'tea actions runs logs 5'
check allow "$GOOD" 'fj actions dispatch ci.yml'
check allow "$GOOD" 'tea api -X POST repos/{owner}/{repo}/issues/12/assets -F attachment=@shot.png'
check allow "$GOOD" 'tea api -X POST repos/{owner}/{repo}/actions/workflows/ci.yml/dispatches -f ref=main'
check allow "$GOOD" 'tea api -X POST repos/{owner}/{repo}/releases -f tag_name=v1'
check allow "$GOOD" 'tea api -X POST repos/{owner}/{repo}/statuses/abc123 -f state=success'
check allow "$GOOD" 'tea releases create --tag v1'
check allow "$GOOD" 'tea issues reopen 12'
check allow "$GOOD" 'tea pulls reopen 12'
check allow "$GOOD" 'tea pulls clean 12'
check allow "$GOOD" 'tea labels delete 3'
check allow "$GOOD" 'tea milestones close v1'
check allow "$GOOD" 'tea times delete 7'
check allow "$GOOD" 'tea times reset 12'
check allow "$GOOD" 'fj issue assign 12 someone'
check allow "$GOOD" 'fj pr checkout 12'
check allow "$GOOD" 'fj repo labels delete x'
check allow "$GOOD" 'fj repo create x'

# Prose, a search, or a heredoc that only names a refused command is not that command
check allow "$GOOD" "echo 'tea issues create --title x'"
check allow "$GOOD" "printf '%s\n' 'fj pr create x'"
check allow "$GOOD" "git log --grep 'fj pr create'"
check allow "$GOOD" 'grep -rn "tea issues create" docs'
check allow "$GOOD" 'git commit -m "Refuse a direct fj pr create and tea issues close"'
check allow "$GOOD" 'cat <<EOF
tea issues create --title x
fj pr merge 12
EOF'
check allow "$GOOD" "cat <<'EOF' > note.md
fj issue close 12
EOF"
check allow "$GOOD" 'echo tea; echo fj'
check allow "$GOOD" 'ls teapot fjord'

# The scripts run `fj` and `tea` inside their own files. That never reaches the hook, which
# reads only the text of the Bash call. Each call of a script below passes.
check allow "$GOOD" "$S/forgejo-issue.sh label 12 --add '⏳in-progress'"
check allow "$GOOD" "$S/forgejo-issue.sh close 12"
check allow "$GOOD" "$S/forgejo-pr.sh ready 12"
check allow "$GOOD" "$S/forgejo-pr.sh draft 12"
check allow "$GOOD" "$S/forgejo-pr.sh merge 12 --method squash --delete-branch"
check allow "$GOOD" "$S/forgejo-comment.sh delete 9"
check allow "$GOOD" "$S/forgejo-comment.sh list 12"
check allow "$GOOD" "$S/forgejo-time.sh add 12 5m"
check allow "$GOOD" "$S/forgejo-label.sh list"
check allow "$GOOD" "$S/forgejo-pr-status.sh 12"
check allow "$GOOD" "$S/forgejo-issue-view.sh 240"
check allow "$GOOD" "bin/watch-pr.sh 12"
check allow "$GOOD" "FORGEJO_TOOL=fj $S/forgejo-issue.sh close 12"

# The text of a script call gets the lint that the script runs. A forgejo-* script is the call.
# Each file holds the host `Utilize`, a word the lint refuses. A real claim line is valid with it
# (a host value is any token). So a file the hook lets through was skipped by the claim rule, not
# passed by the lint. A file that misses the shape goes to the lint and is refused.
printf '⏳ claim host=Utilize session=c1953e1f-84db-48cc-85c2-997b43e05f7d pid=75701 since=2026-10-04T15:00:00Z\n' >"$TMP/claim.txt"
printf '⏳ claim host=Utilize session=c1953e1f pid=75701 since=2026-10-04T15:00:00Z' >"$TMP/claim-nonl.txt"
printf '⏳ claim host=Utilize session=s pid=?\n' >"$TMP/claim-short.txt"
printf '⏳ claim host=Utilize session=s pid=1 since=t\nUtilize it.\n' >"$TMP/claim-two.txt"
printf '⏳ claim host=Utilize session=s pid=1 since=t extra=1\n' >"$TMP/claim-five.txt"
printf ' ⏳ claim host=Utilize session=s pid=1 since=t\n' >"$TMP/claim-lead.txt"
printf '⏳ claim host=Utilize session=s pid=1 since=t Utilize\n' >"$TMP/claim-tail.txt"
printf 'claim host=Utilize session=s pid=1 since=t\n' >"$TMP/claim-noglyph.txt"
printf '\n⏳ claim host=Utilize session=s pid=1 since=t\n' >"$TMP/claim-blank.txt"
printf '⏳ claim host=Utilize session=s pid=1 since=t\r\n' >"$TMP/claim-cr.txt"
cp "$TMP/bad.txt" "$TMP/rel-bad.txt"
cp "$TMP/good.md" "$TMP/rel-good.md"

for sc in forgejo-issue forgejo-pr vcs-issue vcs-pr; do
    check deny  "$GOOD" "$S/$sc.sh create 'Utilize the hook' --body-file $TMP/good.md"
    check deny  "$GOOD" "$S/$sc.sh create 'Add the guard hook' --body-file $TMP/bad.txt"
    check deny  "$GOOD" "$S/$sc.sh create \"Utilize the hook\" --body-file $TMP/good.md"
    check deny  "$GOOD" "$S/$sc.sh create 'Add x' --body-file=$TMP/bad.txt"
    check deny  "$GOOD" "$S/$sc.sh create 'Add the guard hook' --body-file $TMP/trailer.md"
    check allow "$GOOD" "$S/$sc.sh create 'Add the guard hook' --body-file $TMP/good.md"
    check deny  "$GOOD" "$S/$sc.sh edit 12 --title 'Utilize the hook'"
    check deny  "$GOOD" "$S/$sc.sh edit 12 --title='Utilize the hook'"
    check deny  "$GOOD" "$S/$sc.sh edit 12 --body-file $TMP/bad.txt"
    check allow "$GOOD" "$S/$sc.sh edit 12 --title 'Add the guard hook' --body-file $TMP/good.md"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/bad.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/dash.md"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/trailer.md"
    check allow "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/good.md"
    check allow "$GOOD" "$S/$sc.sh comment 12 --repo Grey.ooo/agent-standards --body-file $TMP/good.md"
    check deny  "$TMP"  "$S/$sc.sh comment 12 --body-file rel-bad.txt"
    check allow "$TMP"  "$S/$sc.sh comment 12 --body-file rel-good.md"
done
# A leading draft marker in a pull request title passes (issue 406). The same letters in the
# middle of a title, and the marker in an issue title, get the normal check.
check allow "$GOOD" "$S/forgejo-pr.sh create 'WIP: Add the guard hook' --base main --body-file $TMP/good.md"
check allow "$GOOD" "$S/forgejo-pr.sh create 'WIP: Add the guard hook' --head feature/x --body-file $TMP/good.md"
check allow "$GOOD" "$S/forgejo-pr.sh edit 12 --title 'WIP: Add the guard hook'"
check allow "$GOOD" "$S/forgejo-pr.sh edit 12 --title '[WIP] Add the guard hook'"
check deny  "$GOOD" "$S/forgejo-pr.sh create 'WIP: Utilize the hook' --base main --body-file $TMP/good.md"
check deny  "$GOOD" "$S/forgejo-pr.sh edit 12 --title 'Add the WIP guard hook'"
check deny  "$GOOD" "$S/forgejo-issue.sh create 'WIP: Add the guard hook' --body-file $TMP/good.md"
check deny  "$GOOD" "$S/forgejo-pr.sh create 'Utilize the hook' --draft --base main --body-file $TMP/good.md"
check allow "$GOOD" "$S/forgejo-pr.sh create 'Add the guard hook' --draft --base main --head feature/x --body-file $TMP/good.md"
check deny  "$GOOD" "cd app && $S/forgejo-issue.sh comment 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" "bash $S/forgejo-issue.sh comment 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" ".claude/agent-standards/$S/forgejo-pr.sh comment 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" "FORGEJO_TOOL=tea $S/forgejo-pr.sh comment 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" "forgejo-issue.sh comment 12 --body-file $TMP/bad.txt"
check deny  "$GOOD" "$S/forgejo-comment.sh edit 9 --body-file $TMP/bad.txt"
check allow "$GOOD" "$S/forgejo-comment.sh edit 9 --body-file $TMP/good.md"
check deny  "$GOOD" "$S/forgejo-label.sh create x FBCA04 --desc 'Utilize the label'"
check deny  "$GOOD" "$S/forgejo-label.sh create x FBCA04 --desc='Utilize the label'"
check allow "$GOOD" "$S/forgejo-label.sh create x FBCA04 --desc 'Mark the issue that someone works.'"
check allow "$GOOD" "$S/forgejo-label.sh create '⏳in-progress' FBCA04 --desc 'Someone works on it.'"  # a name is a tag, not prose
check allow "$GOOD" "$S/forgejo-label.sh create 'Utilize' FBCA04"
check allow "$GOOD" "$S/forgejo-label.sh rename 3 '⏳in-progress'"
check deny  "$GOOD" "$S/forgejo-milestone.sh create 'Utilize the hook'"
check deny  "$GOOD" "$S/forgejo-milestone.sh create 'Wave one' --desc 'Utilize the hook'"
check allow "$GOOD" "$S/forgejo-milestone.sh create 'Wave one' --due 2026-12-01 --desc 'The first wave of work.'"
# a file the same command writes does not exist yet. The script lints it.
check allow "$GOOD" "printf 'Utilize it' > $TMP/not-yet.md && $S/forgejo-issue.sh comment 12 --body-file $TMP/not-yet.md"
check allow "$GOOD" "$S/forgejo-issue.sh comment 12 --body-file \"\$F\""
check allow "$GOOD" "$S/forgejo-issue.sh comment 12 --body-file -"

# A claim line is the one comment that skips the lint. The shape is forgejo_is_claim_line's, which
# the hook calls. Only a comment verb skips. A body and a title get the full lint.
for sc in forgejo-issue forgejo-pr; do
    check allow "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim.txt"
    check allow "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-nonl.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-two.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-tail.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-lead.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-cr.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-blank.txt"
    check deny  "$GOOD" "$S/$sc.sh comment 12 --body-file $TMP/claim-five.txt"
    check deny  "$GOOD" "$S/$sc.sh create 'Utilize the hook' --body-file $TMP/claim.txt"
    check deny  "$GOOD" "$S/$sc.sh create 'Add the guard hook' --body-file $TMP/claim-tail.txt"
    check deny  "$GOOD" "$S/$sc.sh edit 12 --body-file $TMP/claim-tail.txt"
done
check allow "$GOOD" "$S/forgejo-comment.sh edit 9 --body-file $TMP/claim.txt"
check deny  "$GOOD" "$S/forgejo-comment.sh edit 9 --body-file $TMP/claim-two.txt"
check deny  "$GOOD" "$S/forgejo-comment.sh edit 9 --body-file $TMP/claim-tail.txt"
check deny  "$GOOD" "$S/forgejo-issue.sh comment 12 --body-file $TMP/claim.txt --body-file $TMP/bad.txt"
# the same shape as the library, row for row: the hook skips what the library calls a claim line
for f in claim claim-nonl claim-short claim-two claim-five claim-lead claim-tail claim-noglyph claim-blank claim-cr; do
    if bash -c '. "$1" && forgejo_is_claim_line "$2"' _ "$REPO/tools/forgejo/vcs-lib.sh" "$TMP/$f.txt"; then lib=allow; else lib=none; fi
    out=$(jq -cn --arg c "$S/forgejo-issue.sh comment 12 --body-file $TMP/$f.txt" --arg d "$GOOD" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if [ "$lib" = allow ] && [ -n "$out" ]; then
        fail=$((fail + 1)); echo "FAIL the library calls $f a claim line, the hook refuses it"
    else
        pass=$((pass + 1))
    fi
done

# The guard fails open where it did before: no Vale on PATH. A refusal needs no Vale.
NOVALE="$TMP/novale"
mkdir -p "$NOVALE"
for t in jq perl git bash; do ln -s "$(command -v $t)" "$NOVALE/$t"; done
if ! PATH="$NOVALE:/usr/bin:/bin" command -v vale >/dev/null 2>&1; then
    NV_OUT=$(jq -cn --arg c "$S/forgejo-issue.sh comment 12 --body-file $TMP/bad.txt" --arg d "$GOOD" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | PATH="$NOVALE:/usr/bin:/bin" CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if [ -z "$NV_OUT" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL no Vale: a script call is refused"; fi
    NV_OUT=$(jq -cn --arg c 'fj pr create "Add x"' --arg d "$GOOD" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
        | PATH="$NOVALE:/usr/bin:/bin" CLAUDE_PROJECT_DIR=$PROJECT "$HOOK")
    if printf '%s' "$NV_OUT" | grep -q '"permissionDecision":"deny"'; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL no Vale: a direct fj write passes"; fi
fi

# A project with no branch lint and no .vale.ini: skip those two checks, keep the rest
PROJECT=$BARE
check deny  "$GOOD" "curl -X POST $F/issues -d '{}'"
check deny  "$GOOD" "PATH=/tmp/fake $S/forgejo-issue.sh list"
check allow "$BAD"  'git commit -m "Add the hook"'
check allow "$GOOD" "git commit -F $TMP/bad.txt"
check deny  "$GOOD" "tea comments add 12 \"\$(cat $TMP/bad.txt)\""             # a refusal needs no .vale.ini
check deny  "$GOOD" "fj issue comment 12 \"\$(cat $TMP/bad.txt)\""
check allow "$GOOD" "tea pulls reject 12 \"\$(cat $TMP/bad.txt)\""             # no .vale.ini: no prose check
check allow "$GOOD" "$S/forgejo-issue.sh create 'Utilize the hook' --body-file $TMP/bad.txt"
check deny  "$GOOD" "$S/forgejo-issue.sh comment 12 --body-file $TMP/trailer.md"  # attribution still refuses
# A body that the same command writes is no file as the hook runs (PR 2686 in someones.computer).
check deny  "$GOOD" "cat > $TMP/new.md <<'X'
Add the guard hook

🤖 Generated with [Claude Code](https://claude.com/claude-code)
X
$S/forgejo-pr.sh create 'Add the guard hook' --body-file $TMP/new.md --draft"
check deny  "$GOOD" "f=\$(mktemp) && printf 'Add the guard hook\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' >\$f && $S/forgejo-pr.sh create 'Add the guard hook' --body-file \$f"
check deny  "$GOOD" "$S/forgejo-pr.sh create 'Add the guard hook' --body-file - --draft <<'X'
Add the guard hook

🤖 Generated with [Claude Code](https://claude.com/claude-code)
X"
check allow "$GOOD" "cat > $TMP/new.md <<'X'
Add the guard hook
X
$S/forgejo-pr.sh create 'Add the guard hook' --body-file $TMP/new.md --draft"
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
settle
bash "$REPO/bin/install.sh" "$WIRED" >/dev/null
check allow "$GOOD" 'git commit -m "Add the hook"'
check allow "$GOOD" 'git push -u origin feature/ok-branch'
settle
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
settle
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
settle
bash "$REPO/bin/install.sh" "$WT_OK" >/dev/null            # the worktree is fixed, main is not
rm -f "$WT_STALE/.claude/agent-standards.stamp"             # this worktree is stale
check allow "$WT_OK" 'git commit -m "Add the hook"'         # worktree correct, main stale: allowed
check allow "$WT_OK" 'git push -u origin feature/wt-ok'
check deny  "$WT_STALE" 'git commit -m "Add the hook"'      # worktree stale: still denied
check deny  "$WT_STALE" 'git push -u origin feature/wt-stale'
settle
bash "$REPO/bin/install.sh" "$WT_MAIN" >/dev/null          # now main is correct, and the stale worktree is not
check deny  "$WT_STALE" 'git commit -m "Add the hook"'      # a correct main must not hide a stale worktree
settle
rm "$WT_MAIN/.claude/agent-standards.stamp"                 # main is stale again, for the script rows
# A submodule keeps a relative core.worktree in its shared config. There `git rev-parse
# --show-toplevel` names a wrong directory from inside a linked worktree. The guard must still
# find the worktree. Every commit in such a worktree was once refused.
mkdir -p "$TMP/decoy/bin" "$TMP/decoy/hooks"          # a tree that looks wired but has no templates
cp "$REPO/bin/install.sh" "$TMP/decoy/bin/"
cp "$REPO/hooks/check-wiring.sh" "$TMP/decoy/hooks/"
settle
git config --file "$WT_MAIN/.git/config" extensions.worktreeConfig true  # git then honours core.worktree in a linked worktree
git config --file "$WT_MAIN/.git/config" core.worktree "$TMP/decoy"
check allow "$WT_OK" 'git commit -m "Add the hook"'
check deny  "$WT_STALE" 'git commit -m "Add the hook"'
settle
git config --file "$WT_MAIN/.git/config" --unset core.worktree
git config --file "$WT_MAIN/.git/config" --unset extensions.worktreeConfig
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
settle
rm "$WIRED/.claude/agent-standards.stamp"
if reason "$GOOD" 'git commit -m "Add the hook"' | grep -q "Checked: .*/proj-wired "; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL the refusal does not name CLAUDE_PROJECT_DIR"
fi

# A refusal names the text it came from (issue 416). These need the project with the lint.
PROJECT=$FULL
if reason "$GOOD" "$S/forgejo-pr.sh edit 12 --title 'Utilize the hook'" | grep -q "In the title:"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL a title refusal does not name the title"
fi
if reason "$GOOD" "$S/forgejo-pr.sh create 'Add the guard hook' --base main --body-file $TMP/bad.txt" | grep -q "In the body:"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL a body refusal does not name the body"
fi
if reason "$GOOD" "$S/forgejo-issue.sh comment 12 --body-file $TMP/bad.txt" | grep -q "In the comment:"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL a comment refusal does not name the comment"
fi
if reason "$GOOD" "$S/forgejo-label.sh create x FBCA04 --desc 'Utilize the label'" | grep -q "In the description:"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); echo "FAIL a description refusal does not name the description"
fi
# A repeat of one text in one alex scope reads the kept answer. The scope holds one answer for
# two calls, and the two calls print the same findings.
REPEAT_SCOPE="$TMP/repeat-probe"
r1=$(cd "$REPO" && ALEX_PROBE_CACHE=$REPEAT_SCOPE tools/vale/lint-prose.sh 'Utilize the new hook; it helps.' 2>&1)
r2=$(cd "$REPO" && ALEX_PROBE_CACHE=$REPEAT_SCOPE tools/vale/lint-prose.sh 'Utilize the new hook; it helps.' 2>&1)
kept=$(find "$TMP" -maxdepth 1 -name 'repeat-probe--report.*' | wc -l | tr -d ' ')
if [ "$r1" = "$r2" ] && [ "$kept" -le 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL a repeat in one alex scope differs or keeps $kept answers"; fi
ALEX_PROBE_CACHE=$REPEAT_SCOPE "$HERE/../tools/alex/run-alex.sh" --stop
# fails open on junk
out=$(printf 'not json' | "$HOOK")
if [ -z "$out" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL junk input"; fi

settle
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
