#!/usr/bin/env bash
# Test for bin/install.sh and for the drift report in hooks/check-wiring.sh. Run it from
# anywhere:  bin/install.test.sh
#
# Each case builds a scratch consuming project. Its .claude/agent-standards is a copy of this
# working tree, put under its own git history, so the stamp has a commit to record. Needs jq,
# git, and tar. It never touches the real repo.
# Each `expect` reads the $? of the test line just before it, on purpose.
# shellcheck disable=SC2319
set -uo pipefail
# A pipeline run of check-wiring.sh --ci only warns on drift. These cases test the local mode.
unset GITHUB_ACTIONS GITHUB_BASE_REF CI

for tool in jq git tar; do
    command -v "$tool" >/dev/null 2>&1 || { echo "install.test: $tool is not installed" >&2; exit 2; }
done

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

GIT=(git -c user.name=test -c user.email=test@example.invalid)
pass=0 fail=0

ok() { pass=$((pass + 1)); }
# A red check prints the size, the start, and the end of the last output the test read, so a CI
# log shows what the install said. See issue 597.
bad() {
    fail=$((fail + 1))
    echo "FAIL $1"
    local o=${out:-}
    echo "    out: ${#o} bytes, $(printf '%s\n' "$o" | wc -l) lines"
    printf '%s\n' "${out:-}" | head -n 12 | sed 's/^/    head: /'
    printf '%s\n' "${out:-}" | tail -n 12 | sed 's/^/    tail: /'
}
expect() {  # description, condition exit status
    if [ "$2" -eq 0 ]; then ok; else bad "$1"; fi
}

# A consuming project: the submodule copy, its own history, and the two CLAUDE.md facts.
new_project() {
    local p="$TMP/$1"
    mkdir -p "$p/.claude/agent-standards"
    git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$p/.claude/agent-standards" -xf -
    "${GIT[@]}" -C "$p/.claude/agent-standards" init -q -b main
    "${GIT[@]}" -C "$p/.claude/agent-standards" add -A
    "${GIT[@]}" -C "$p/.claude/agent-standards" commit -q -m "Copy the standards"
    printf '[submodule ".claude/agent-standards"]\n\tpath = .claude/agent-standards\n' >"$p/.gitmodules"
    printf '@.claude/agent-standards/CLAUDE.md\n\n## Quality gate\n\n| Check | Command |\n|---|---|\n| test | make test |\n' >"$p/CLAUDE.md"
    : >"$p/hk.pkl"   # a project with no hk.pkl gets a session note. These cases test silence.
    "${GIT[@]}" -C "$p" init -q -b main   # the session check warns on a folder with no git repository
    printf '%s' "$p"
}
# The session check lists a missing fj or tea. A CI machine has neither. Stubs that print one
# login keep the "silent" cases about the wiring and not about this machine.
STUBS="$TMP/stubs"
mkdir -p "$STUBS"
for t in fj tea; do
    printf '#!/bin/sh\necho "stub https://git.example.invalid robot"\n' >"$STUBS/$t"
    chmod +x "$STUBS/$t"
done
export PATH="$STUBS:$PATH"
install() { bash "$1/.claude/agent-standards/bin/install.sh" "${@:2}" "$1"; }
check() { bash "$1/.claude/agent-standards/bin/install.sh" --check "$1"; }
wiring() { CLAUDE_PROJECT_DIR="$1" bash "$1/.claude/agent-standards/hooks/check-wiring.sh" "${@:2}"; }

# --- A fresh project fails the check, then a run installs everything ---------
P=$(new_project fresh)
out=$(check "$P"); rc=$?
expect "fresh: --check exits 1" $((rc == 1 ? 0 : 1))
grep -q 'stamp is missing' <<<"$out"; expect "fresh: the report names the stamp" $?
grep -q 'vcs-guard.sh is missing' <<<"$out"; expect "fresh: the report names a missing symlink" $?
[ ! -e "$P/.claude/settings.json" ]; expect "fresh: --check writes nothing" $?

install "$P" >/dev/null; rc=$?
expect "install exits 0" "$rc"
for h in vcs-guard.sh check-local-credentials.sh check-workroot-branch.sh triage-loop-stop.sh check-green-claims.sh check-red-check.sh check-open-guesses.sh clearinghouse-no-ask.sh run-late-checklists.sh; do
    [ -e "$P/.claude/hooks/$h" ] && [ -L "$P/.claude/hooks/$h" ]; expect "install links $h" $?
done
[ -L "$P/.claude/hooks/project-state.sh" ] && [ -L "$P/.claude/hooks/worktree-create.sh" ] \
    && [ "$(readlink "$P/.claude/hooks/project-state.sh")" = "../agent-standards/bin/project-state.sh" ] \
    && [ -x "$P/.claude/hooks/project-state.sh" ]; expect "install links project-state.sh beside worktree-create.sh" $?
cmp -s "$P/.claude/check-wiring.sh" "$REPO/hooks/check-wiring.sh"; expect "install copies check-wiring.sh" $?
[ -x "$P/.claude/check-wiring.sh" ]; expect "the copy is executable" $?
jq -e '.permissions.deny | index("Bash(gh *)")' "$P/.claude/settings.json" >/dev/null; expect "settings: deny list merged" $?
jq -e '.hooks.PreToolUse[0].hooks[0].command | test("vcs-guard")' "$P/.claude/settings.json" >/dev/null; expect "settings: vcs-guard registered" $?
# The old plain entry for the late-checklist hook is replaced by the repairing command (issue 448).
jq -e '[.hooks.SessionStart[].hooks[].command | select(contains("run-late-checklists"))] | length == 1 and (.[0] | contains("check-wiring.sh"))' "$P/.claude/settings.json" >/dev/null; expect "settings: one late-checklist entry, with the wiring repair" $?
# shellcheck disable=SC2016  # the text is the literal command
old='"$CLAUDE_PROJECT_DIR"/.claude/hooks/run-late-checklists.sh'
jq --arg o "$old" '.hooks.SessionStart += [{hooks:[{type:"command",command:$o,timeout:15}]}]' "$P/.claude/settings.json" >"$P/s.tmp" && mv "$P/s.tmp" "$P/.claude/settings.json"
install "$P" >/dev/null
jq -e --arg o "$old" '[.hooks.SessionStart[].hooks[].command | select(contains("run-late-checklists"))] | length == 1 and (.[0] != $o)' "$P/.claude/settings.json" >/dev/null; expect "settings: the installer drops the old plain entry" $?
# The write commands of git are denied in Bash (issue 364). The installer permits nothing.
for c in commit push merge rebase; do
    jq -e --arg c "Bash(git $c)" --arg d "Bash(git $c *)" '.permissions.deny | index($c) and index($d)' "$P/.claude/settings.json" >/dev/null; expect "settings: a bare git $c is denied" $?
done
jq -e '.permissions.deny | index("Bash(git branch -D*)") and index("Bash(git switch -c *)") and index("Bash(git checkout -b *)")' "$P/.claude/settings.json" >/dev/null; expect "settings: the branch writes of git are denied" $?
jq -e '.permissions.deny | index("Bash(git status*)") | not' "$P/.claude/settings.json" >/dev/null; expect "settings: a read-only git command stays open" $?
jq -e '(.permissions.allow // []) | length == 0' "$P/.claude/settings.json" >/dev/null; expect "settings: the installer adds no allow entry (the user decided, issue 364)" $?
jq -e '[.permissions.deny[] | select(test("vcs-"))] | length == 0' "$P/.claude/settings.json" >/dev/null; expect "settings: no deny entry blocks a checked script" $?
jq -e '[.hooks.SessionStart[].hooks[].command] | any(test("check-wiring"))' "$P/.claude/settings.json" >/dev/null; expect "settings: check-wiring registered" $?
jq -e '[.hooks.Stop[].hooks[].command] | any(test("triage-loop-stop"))' "$P/.claude/settings.json" >/dev/null; expect "settings: triage-loop-stop registered as a Stop hook" $?
jq -e '[.hooks.Stop[].hooks[].command] | any(test("check-green-claims"))' "$P/.claude/settings.json" >/dev/null; expect "settings: check-green-claims registered as a Stop hook" $?
jq -e '[.hooks.Stop[].hooks[].command] | any(test("check-red-check"))' "$P/.claude/settings.json" >/dev/null; expect "settings: check-red-check registered as a Stop hook" $?
jq -e '[.hooks.Stop[].hooks[].command] | any(test("check-open-guesses"))' "$P/.claude/settings.json" >/dev/null; expect "settings: check-open-guesses registered as a Stop hook" $?
jq -e '[.hooks.PreToolUse[].hooks[].command] | any(test("clearinghouse-no-ask"))' "$P/.claude/settings.json" >/dev/null; expect "settings: clearinghouse-no-ask registered as a PreToolUse hook" $?
[ "$(tr -d '[:space:]' <"$P/.claude/agent-standards.stamp")" = "$(git -C "$P/.claude/agent-standards" rev-parse HEAD)" ]; expect "the stamp holds the submodule commit" $?
[ "$(readlink "$P/.claude/skills/ask-me-questions")" = "../agent-standards/skills/ask-me-questions" ] && [ -f "$P/.claude/skills/ask-me-questions/SKILL.md" ]; expect "install links the ask-me-questions skill" $?
[ "$(readlink "$P/.claude/commands/ask-me-questions.md")" = "../agent-standards/commands/ask-me-questions.md" ]; expect "install links the ask-me-questions command" $?
[ ! -e "$P/.claude/skills/port-to-sw-agents" ]; expect "install leaves port-to-sw-agents out" $?

[ "$(readlink "$P/bin/ward-table.sh")" = "../.claude/agent-standards/bin/ward-table.sh" ]; expect "install links bin/ward-table.sh into the submodule" $?
[ -x "$P/bin/ward-table.sh" ]; expect "the ward table link can run" $?
[ "$(readlink "$P/bin/check-pipeline-docs.sh")" = "../.claude/agent-standards/scripts/check-pipeline-docs.sh" ] && [ -x "$P/bin/check-pipeline-docs.sh" ]; expect "install links bin/check-pipeline-docs.sh into the submodule" $?
[ "$(readlink "$P/bin/check-dev-session.py")" = "../.claude/agent-standards/bin/check-dev-session.py" ] && [ -x "$P/bin/check-dev-session.py" ]; expect "install links bin/check-dev-session.py into the submodule" $?
[ "$(readlink "$P/.claude/skills/dev-session")" = "../agent-standards/skills/dev-session" ] && [ -f "$P/.claude/skills/dev-session/briefs.md" ] && [ -f "$P/.claude/skills/status-of-the-room/SKILL.md" ] && [ -f "$P/.claude/skills/dev-session-stop/SKILL.md" ] && [ -f "$P/.claude/skills/dev-task/SKILL.md" ] && [ -e "$P/.claude/commands/dev-task.md" ]; expect "install links the dev-session skills" $?
[ -f "$P/.claude/agent-standards/templates/ci-pipeline-doc.md" ] && [ -f "$P/.claude/skills/ci-pipeline-docs/SKILL.md" ]; expect "a consumer reaches the pipeline doc template and skill" $?

# The scripts that stay are linked and can run from the project's bin/.
for s in board session heal-label attach tick-merge feedback; do
    [ "$(readlink "$P/bin/vcs-$s.sh")" = "../.claude/agent-standards/tools/forgejo/vcs-$s.sh" ] && [ -x "$P/bin/vcs-$s.sh" ]; expect "install links bin/vcs-$s.sh into the submodule" $?
done
[ -f "$P/.claude/agent-standards/tools/forgejo/vcs-lib.sh" ]; expect "the lib is there for the scripts that stay" $?
# The removed wrappers and the old forgejo- names get no link.
for s in commit push branch merge rebase pr issue comment statuses; do
    [ ! -e "$P/bin/vcs-$s.sh" ] && [ ! -e "$P/bin/forgejo-$s.sh" ]; expect "install links no bin/vcs-$s.sh or bin/forgejo-$s.sh" $?
done
[ ! -e "$P/bin/vcs-lib.sh" ] && [ ! -e "$P/bin/vcs-test-lib.sh" ] && [ ! -e "$P/bin/vcs-bin-lib.sh" ]; expect "the libs get no link" $?

check "$P" >/dev/null; expect "installed: --check exits 0" $?
rm "$P/bin/vcs-board.sh"
out=$(check "$P"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'bin/vcs-board.sh is missing' <<<"$out"; expect "--check names a missing pack script link" $?
install "$P" >/dev/null
[ -L "$P/bin/vcs-board.sh" ]; expect "install restores the pack script link" $?
rm "$P/bin/ward-table.sh"
out=$(check "$P"); rc=$?
[ "$rc" -eq 1 ] && grep -q 'bin/ward-table.sh is missing' <<<"$out"; expect "--check names a missing ward table link" $?
install "$P" >/dev/null
[ -L "$P/bin/ward-table.sh" ]; expect "install restores the ward table link" $?
rm "$P/bin/ward-table.sh"
printf '#!/bin/sh\n' >"$P/bin/ward-table.sh"
out=$(install "$P"); rc=$?
[ "$rc" -eq 1 ] && [ ! -L "$P/bin/ward-table.sh" ]; expect "install leaves a real bin/ward-table.sh alone" $?
rm "$P/bin/ward-table.sh"
install "$P" >/dev/null
before=$(cat "$P/.claude/settings.json")
out=$(install "$P"); rc=$?
expect "second install exits 0" "$rc"
grep -q 'already up to date' <<<"$out"; expect "second install reports no change" $?
[ "$before" = "$(cat "$P/.claude/settings.json")" ]; expect "second install leaves settings.json alone" $?
wiring "$P" --ci 2>/dev/null; expect "installed: check-wiring --ci exits 0" $?
[ -z "$(wiring "$P")" ]; expect "installed: check-wiring is silent" $?

# --- Keys the project owns survive the merge ---------------------------------
P=$(new_project owned)
mkdir -p "$P/.claude"
cat >"$P/.claude/settings.json" <<'EOF'
{"permissions":{"deny":["Bash(tofu destroy*)","Bash(gh *)"],"allow":["Bash(ls)"]},"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"x"}]}]}}
EOF
install "$P" >/dev/null
jq -e '.model == "opus" and .permissions.allow == ["Bash(ls)"] and (.hooks.Stop | length == 4) and .hooks.Stop[0].hooks[0].command == "x"' "$P/.claude/settings.json" >/dev/null; expect "owned: unrelated keys survive, and a Stop hook of the project stays first" $?
jq -e --slurpfile t "$REPO/templates/vcs-guard.settings.json" '.permissions.deny == (["Bash(tofu destroy*)"] + $t[0].permissions.deny)' "$P/.claude/settings.json" >/dev/null; expect "owned: deny list keeps order and adds no duplicate" $?
jq -e --slurpfile t "$REPO/templates/vcs-guard.settings.json" '.permissions.allow == ["Bash(ls)"] and ($t[0].permissions.allow // []) == []' "$P/.claude/settings.json" >/dev/null; expect "owned: the allow list of the project stays as it was, and the template has none" $?

# --- A stale copy of check-wiring.sh -----------------------------------------
P=$(new_project stale)
install "$P" >/dev/null
printf '\n# old\n' >>"$P/.claude/check-wiring.sh"
out=$(check "$P"); rc=$?
expect "stale copy: --check exits 1" $((rc == 1 ? 0 : 1))
grep -q 'stale copy' <<<"$out"; expect "stale copy: the report says so" $?
install "$P" >/dev/null
check "$P" >/dev/null; expect "stale copy: install repairs it" $?

# --- The restamp workflow ----------------------------------------------------
P=$(new_project nociwf)
install "$P" >/dev/null
[ ! -e "$P/.github" ]; expect "restamp: a project with no workflows gets none" $?
check "$P" >/dev/null; expect "restamp: and --check stays clean" $?

P=$(new_project cihealed)
mkdir -p "$P/.github/workflows"
out=$(check "$P"); rc=$?
grep -q 'restamp-agent-standards.yml is missing' <<<"$out"; expect "restamp: --check names the missing workflow" $?
install "$P" >/dev/null
cmp -s "$P/.github/workflows/restamp-agent-standards.yml" "$REPO/templates/workflows/restamp-agent-standards.yml"; expect "restamp: install copies the workflow" $?
check "$P" >/dev/null; expect "restamp: --check is clean after install" $?
printf '\n# old\n' >>"$P/.github/workflows/restamp-agent-standards.yml"
out=$(check "$P"); rc=$?
grep -q 'restamp-agent-standards.yml is a stale copy' <<<"$out"; expect "restamp: --check names a stale workflow" $?
install "$P" >/dev/null
check "$P" >/dev/null; expect "restamp: install repairs a stale workflow" $?

# --- The wiring check in CI --------------------------------------------------
P=$(new_project ciwiring)
mkdir -p "$P/.github/workflows"
printf 'name: ci\njobs:\n  t:\n    steps:\n      - uses: actions/checkout@v7\n' >"$P/.github/workflows/ci.yml"
install "$P" >/dev/null
out=$(check "$P"); rc=$?
[ "$rc" -eq 0 ]; expect "wiring ci: install adds the template, then --check is clean" $?
cmp -s "$P/.github/workflows/check-agent-standards-wiring.yml" "$REPO/templates/workflows/check-agent-standards-wiring.yml"; expect "wiring ci: the copy matches the template" $?
T="$REPO/templates/workflows/check-agent-standards-wiring.yml"
grep -q 'submodules: true' "$T"; expect "wiring ci: the template still checks out submodules" $?
# shellcheck disable=SC2016
grep -qF 'token: ${{ secrets.PRIVATE_SUBMODULE_TOKEN || github.token }}' "$T"; expect "wiring ci: the template takes an optional private submodule token" $?
! grep -q 'GIT_CONFIG' "$T"; expect "wiring ci: the template sets no insteadOf rewrite, which the checkout header beats" $?
printf '\n# old\n' >>"$P/.github/workflows/check-agent-standards-wiring.yml"
out=$(check "$P"); grep -q 'check-agent-standards-wiring.yml is a stale copy' <<<"$out"; expect "wiring ci: --check names a stale copy" $?

P=$(new_project ciwired)
mkdir -p "$P/.github/workflows"
printf 'jobs:\n  t:\n    steps:\n      - uses: actions/checkout@v7\n        with:\n          submodules: true\n      - run: .claude/agent-standards/hooks/check-wiring.sh --ci\n' >"$P/.github/workflows/ci.yml"
install "$P" >/dev/null
[ ! -e "$P/.github/workflows/check-agent-standards-wiring.yml" ]; expect "wiring ci: a project that runs the check gets no template" $?

# --- The actions address of the project ---------------------------------------
P=$(new_project actionsurl)
mkdir -p "$P/.github/workflows"
printf 'name: ci\njobs:\n  t:\n    steps:\n      - run: true\n' >"$P/.github/workflows/ci.yml"
printf '# The runner fetches its actions from this forge.\nhttps://git.example.invalid/\n' >"$P/.claude/actions-url"
install "$P" >/dev/null
out=$(check "$P"); rc=$?
[ "$rc" -eq 0 ]; expect "actions url: install renders both workflows, then --check is clean" $?
for wf in restamp-agent-standards.yml check-agent-standards-wiring.yml; do
    grep -q 'uses: https://git.example.invalid/actions/checkout@' "$P/.github/workflows/$wf"; expect "actions url: $wf names the mirror" $?
    ! grep -q 'uses: actions/' "$P/.github/workflows/$wf"; expect "actions url: $wf keeps no short form" $?
done
cp "$REPO/templates/workflows/restamp-agent-standards.yml" "$P/.github/workflows/restamp-agent-standards.yml"
out=$(check "$P"); rc=$?
grep -q 'restamp-agent-standards.yml is a stale copy' <<<"$out"; expect "actions url: a raw copy of the template is stale" $?
printf '\n# old\n' >>"$P/.github/workflows/check-agent-standards-wiring.yml"
out=$(check "$P"); grep -q 'check-agent-standards-wiring.yml is a stale copy' <<<"$out"; expect "actions url: an edited rendered copy is stale" $?
install "$P" >/dev/null
check "$P" >/dev/null; expect "actions url: install repairs both copies" $?
printf 'git.example.invalid\n' >"$P/.claude/actions-url"
out=$(check "$P"); rc=$?
expect "actions url: a bad address fails --check" $((rc == 1 ? 0 : 1))
grep -q 'actions-url holds .git.example.invalid., which is not a plain https address' <<<"$out"; expect "actions url: the report names the bad address" $?
rm "$P/.claude/actions-url"
install "$P" >/dev/null
cmp -s "$P/.github/workflows/restamp-agent-standards.yml" "$REPO/templates/workflows/restamp-agent-standards.yml"; expect "actions url: with no file, the copy is the template again" $?

# --- A real file where a symlink belongs is never overwritten ----------------
P=$(new_project conflict)
mkdir -p "$P/.claude/hooks"
printf '#!/bin/sh\necho mine\n' >"$P/.claude/hooks/vcs-guard.sh"
out=$(install "$P"); rc=$?
expect "conflict: install exits 1" $((rc == 1 ? 0 : 1))
grep -q 'echo mine' "$P/.claude/hooks/vcs-guard.sh"; expect "conflict: the file is untouched" $?
[ ! -e "$P/.claude/agent-standards.stamp" ]; expect "conflict: no stamp is written" $?
grep -q 'not a symlink' <<<"$out"; expect "conflict: the report names it" $?

grep -q 'differs from the canonical file' <<<"$out"; expect "conflict: the report says the file differs" $?
grep -q 'diff -r' <<<"$out"; expect "conflict: the report gives a diff hint" $?
# A red check above hides what the install said. Print it, so the CI log shows the cause.
if ! grep -q 'diff -r' <<<"$out"; then
    printf 'conflict: the install exited %s and printed:\n%s\n' "$rc" "$out" >&2
fi

# --- A real copy that matches the canonical file becomes a symlink -------------
P=$(new_project samecopy)
install "$P" >/dev/null
rm "$P/.claude/commands/whats-next.md" "$P/.claude/hooks/vcs-guard.sh" "$P/.claude/skills/hourly-qc"
cp "$P/.claude/agent-standards/commands/whats-next.md" "$P/.claude/commands/whats-next.md"
cp "$P/.claude/agent-standards/hooks/vcs-guard.sh" "$P/.claude/hooks/vcs-guard.sh"
cp -R "$P/.claude/agent-standards/skills/hourly-qc" "$P/.claude/skills/hourly-qc"
out=$(check "$P"); rc=$?
expect "samecopy: --check exits 1" $((rc == 1 ? 0 : 1))
grep -q 'whats-next.md is a real copy of the canonical file' <<<"$out"; expect "samecopy: --check names the copy" $?
[ ! -L "$P/.claude/commands/whats-next.md" ]; expect "samecopy: --check changes nothing" $?
install "$P" >/dev/null; expect "samecopy: install exits 0" $?
[ "$(readlink "$P/.claude/commands/whats-next.md")" = ../agent-standards/commands/whats-next.md ]; expect "samecopy: the command is a symlink" $?
[ "$(readlink "$P/.claude/hooks/vcs-guard.sh")" = ../agent-standards/hooks/vcs-guard.sh ]; expect "samecopy: the hook is a symlink" $?
[ "$(readlink "$P/.claude/skills/hourly-qc")" = ../agent-standards/skills/hourly-qc ]; expect "samecopy: the skill directory is a symlink" $?
check "$P" >/dev/null; expect "samecopy: --check is clean after install" $?
CLAUDE_PROJECT_DIR="$P" bash "$P/.claude/check-wiring.sh" --ci 2>/dev/null; expect "samecopy: check-wiring --ci passes" $?
# One differing file still blocks, and the identical one beside it is not touched.
rm "$P/.claude/commands/whats-next.md" "$P/.claude/commands/dev-session.md"
cp "$P/.claude/agent-standards/commands/dev-session.md" "$P/.claude/commands/dev-session.md"
printf 'changed\n' >"$P/.claude/commands/whats-next.md"
install "$P" >/dev/null; rc=$?
expect "samecopy: a differing file blocks the install" $((rc == 1 ? 0 : 1))
grep -qx changed "$P/.claude/commands/whats-next.md"; expect "samecopy: the differing file is untouched" $?

# --- A copy of an earlier canonical file becomes a symlink ---------------------
# A pin bump leaves such a copy. It holds no edit of the project, so no byte is lost.
P=$(new_project oldcopy)
install "$P" >/dev/null
rm "$P/.claude/hooks/vcs-guard.sh"
cp "$P/.claude/agent-standards/hooks/vcs-guard.sh" "$P/.claude/hooks/vcs-guard.sh"
printf '# newer\n' >>"$P/.claude/agent-standards/hooks/vcs-guard.sh"
"${GIT[@]}" -C "$P/.claude/agent-standards" commit -q -am "Change the guard"
out=$(check "$P"); rc=$?
expect "oldcopy: --check exits 1" $((rc == 1 ? 0 : 1))
grep -q 'vcs-guard.sh is an old copy of the canonical file' <<<"$out"; expect "oldcopy: --check names the copy" $?
out=$(install "$P"); rc=$?
expect "oldcopy: install exits 0" "$rc"
[ "$(readlink "$P/.claude/hooks/vcs-guard.sh")" = ../agent-standards/hooks/vcs-guard.sh ]; expect "oldcopy: the hook is a symlink" $?

# --- A project can own a copy, listed in .claude/own-copies --------------------
P=$(new_project own)
install "$P" >/dev/null
rm "$P/.claude/skills/dev-session" "$P/.claude/commands/dev-session.md" "$P/.claude/hooks/vcs-guard.sh"
mkdir "$P/.claude/skills/dev-session"
printf 'mine\n' >"$P/.claude/skills/dev-session/SKILL.md"
printf 'mine\n' >"$P/.claude/commands/dev-session.md"
printf '#!/bin/sh\necho mine\n' >"$P/.claude/hooks/vcs-guard.sh"
out=$(check "$P"); rc=$?
expect "own: real copies with no list fail the check" $((rc == 1 ? 0 : 1))
grep -q 'dev-session is not a symlink' <<<"$out"; expect "own: the report names the unlisted copy" $?
cat >"$P/.claude/own-copies" <<'LIST'
# Copies this project owns.
.claude/skills/dev-session   The room needs a custom role
./.claude/commands/dev-session.md/   Same reason, trailing slash and dot are fine

.claude/hooks/vcs-guard.sh	A tab separates this reason
LIST
check "$P" >/dev/null; expect "own: listed copies pass the check" $?
install "$P" >/dev/null; expect "own: install exits 0" $?
[ -d "$P/.claude/skills/dev-session" ] && [ ! -L "$P/.claude/skills/dev-session" ]; expect "own: install keeps the skill copy" $?
grep -q 'echo mine' "$P/.claude/hooks/vcs-guard.sh"; expect "own: install keeps the hook copy" $?
grep -qx mine "$P/.claude/commands/dev-session.md"; expect "own: install keeps the command copy" $?
CLAUDE_PROJECT_DIR="$P" bash "$P/.claude/check-wiring.sh" --ci 2>/dev/null; expect "own: check-wiring --ci passes" $?
out=$(wiring "$P"); [ -z "$out" ]; expect "own: the session check is silent" $?
# An unlisted real file still fails, even with a list.
printf 'mine\n' >"$P/.claude/commands/other-own.md"
rm "$P/.claude/commands/whats-next.md"; printf 'mine\n' >"$P/.claude/commands/whats-next.md"
out=$(check "$P"); rc=$?
expect "own: a real file off the list still fails" $((rc == 1 ? 0 : 1))
grep -q 'whats-next.md is not a symlink' <<<"$out"; expect "own: the report names the unlisted file" $?
rm "$P/.claude/commands/whats-next.md" "$P/.claude/commands/other-own.md"
ln -s ../agent-standards/commands/whats-next.md "$P/.claude/commands/whats-next.md"
check "$P" >/dev/null; expect "own: back to clean" $?
# A listed path that is still a symlink fails, and the installer leaves it alone.
printf '.claude/commands/whats-next.md  Listed by mistake\n' >>"$P/.claude/own-copies"
out=$(check "$P"); rc=$?
expect "own: a listed symlink fails" $((rc == 1 ? 0 : 1))
grep -q 'whats-next.md is listed in .claude/own-copies but is a symlink' <<<"$out"; expect "own: the report names the listed symlink" $?
install "$P" >/dev/null; rc=$?
expect "own: install blocks on a listed symlink" $((rc == 1 ? 0 : 1))
[ -L "$P/.claude/commands/whats-next.md" ]; expect "own: install leaves the listed symlink" $?
CLAUDE_PROJECT_DIR="$P" bash "$P/.claude/check-wiring.sh" --ci 2>/dev/null; rc=$?
expect "own: check-wiring --ci fails on a listed symlink" $((rc == 1 ? 0 : 1))
# A listed path that does not exist, a path with no reason, and a path nothing manages.
printf '.claude/skills/dev-session  The room needs a custom role\n.claude/skills/hourly-qc  Gone\n' >"$P/.claude/own-copies"
rm "$P/.claude/skills/hourly-qc"
out=$(check "$P")
grep -q 'hourly-qc is listed in .claude/own-copies but does not exist' <<<"$out"; expect "own: a missing listed path is reported" $?
printf '.claude/skills/dev-session\n' >"$P/.claude/own-copies"
out=$(check "$P")
grep -q 'lists .claude/skills/dev-session with no reason' <<<"$out"; expect "own: a path with no reason is reported" $?
printf '.claude/skills/dev-sesion  A typo\n' >"$P/.claude/own-copies"
out=$(check "$P")
grep -q 'lists .claude/skills/dev-sesion, which the installer does not link' <<<"$out"; expect "own: a path nothing manages is reported" $?

# --- A submodule bump shows up, with the changed files ------------------------
P=$(new_project bump)
install "$P" >/dev/null
mkdir -p "$P/.claude/agent-standards/skills/brand-new"
printf -- '---\nname: brand-new\n---\n' >"$P/.claude/agent-standards/skills/brand-new/SKILL.md"
"${GIT[@]}" -C "$P/.claude/agent-standards" add -A
"${GIT[@]}" -C "$P/.claude/agent-standards" commit -q -m "Add a skill"
out=$(check "$P"); rc=$?
expect "bump: --check exits 1" $((rc == 1 ? 0 : 1))
grep -q 'moved from' <<<"$out"; expect "bump: the report says the pin moved" $?
grep -Eq 'A[[:space:]]+skills/brand-new/SKILL.md' <<<"$out"; expect "bump: the report lists the new file" $?
session=$(wiring "$P"); rc=$?
expect "bump: check-wiring exits 0 in session mode" "$rc"
grep -q 'WARNING: this project' <<<"$session"; expect "bump: session mode warns" $?
grep -q 'brand-new/SKILL.md' <<<"$session"; expect "bump: the warning carries the file list" $?
grep -q 'status report' <<<"$session"; expect "bump: the warning is a status report" $?
grep -q 'Do not change .claude/' <<<"$session"; expect "bump: the warning orders no change to .claude/" $?
grep -q 'Run .claude/agent-standards/bin/install.sh' <<<"$session"; test $? -ne 0; expect "bump: the warning does not order an installer run" $?
wiring "$P" --ci 2>/dev/null; rc=$?
expect "bump: check-wiring --ci exits 1" $((rc == 1 ? 0 : 1))
install "$P" >/dev/null
check "$P" >/dev/null; expect "bump: install clears it" $?

# --- A new worktree gets its submodule, with no manual step ------------------
# A real submodule, because a copy under .claude/ is not one. git blocks a local file URL for a
# submodule clone by default, so these cases allow it for the whole test process.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
mkdir -p "$TMP/upstream"
git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$TMP/upstream" -xf -
"${GIT[@]}" -C "$TMP/upstream" init -q -b main
"${GIT[@]}" -C "$TMP/upstream" add -A
"${GIT[@]}" -C "$TMP/upstream" commit -q -m "Copy the standards"

new_worktree_project() {  # name -> a committed project that holds a real submodule
    local p="$TMP/$1"
    mkdir -p "$p"
    "${GIT[@]}" -C "$p" init -q -b main
    "${GIT[@]}" -C "$p" submodule add -q "$TMP/upstream" .claude/agent-standards
    printf '@.claude/agent-standards/CLAUDE.md\n\n## Quality gate\n\n| Check | Command |\n|---|---|\n| test | make test |\n' >"$p/CLAUDE.md"
    : >"$p/hk.pkl"   # a project with no hk.pkl gets a session note. These cases test silence.
    bash "$p/.claude/agent-standards/bin/install.sh" "$p" >/dev/null
    "${GIT[@]}" -C "$p" add -A
    "${GIT[@]}" -C "$p" commit -q -m "Adopt the standards"
    printf '%s' "$p"
}

P=$(new_worktree_project wt-main)
"${GIT[@]}" -C "$P" worktree add -q "$TMP/wt-a" -b wt-a
[ ! -f "$TMP/wt-a/.claude/agent-standards/CLAUDE.md" ]; expect "worktree: the submodule starts empty" $?
out=$(CLAUDE_PROJECT_DIR="$TMP/wt-a" bash "$TMP/wt-a/.claude/check-wiring.sh"); rc=$?
expect "worktree: check-wiring exits 0" "$rc"
[ -z "$out" ]; expect "worktree: check-wiring is silent" $?
[ -f "$TMP/wt-a/.claude/agent-standards/CLAUDE.md" ]; expect "worktree: check-wiring populates the submodule" $?
[ -e "$TMP/wt-a/.claude/hooks/vcs-guard.sh" ]; expect "worktree: the hook symlink resolves" $?
grep -q . < <(find "$P/.git/worktrees/wt-a/modules" -name alternates); expect "worktree: the clone borrows the main checkout objects" $?
CLAUDE_PROJECT_DIR="$TMP/wt-a" bash "$TMP/wt-a/.claude/check-wiring.sh" --ci 2>/dev/null; expect "worktree: --ci passes after the heal" $?

# A new worktree made by the linked create script gets the state file, with no warning.
out=$(cd "$P" && CLAUDE_PROJECT_DIR="$P" "$P/.claude/hooks/worktree-create.sh" wt-state 2>"$TMP/wt-state.err"); rc=$?
expect "worktree: the linked create script exits 0" "$rc"
[ -L "$out/.agent-standards-state.yml" ] && [ -f "$P/.agent-standards-state.yml" ]; expect "worktree: the new worktree gets the state file" $?
! grep -q '^ *! .*state' "$TMP/wt-state.err"; expect "worktree: no state file warning" $?
(cd "$P" && CLAUDE_PROJECT_DIR="$P" bash .claude/hooks/project-state.sh validate >/dev/null 2>&1); expect "worktree: the linked helper validates the file" $?

# The main checkout holds no submodule either. The heal falls back to the submodule URL.
"${GIT[@]}" -C "$P" submodule deinit -q -f .claude/agent-standards
"${GIT[@]}" -C "$P" worktree add -q "$TMP/wt-b" -b wt-b
out=$(CLAUDE_PROJECT_DIR="$TMP/wt-b" bash "$P/.claude/check-wiring.sh"); rc=$?
expect "worktree, bare main: check-wiring exits 0" "$rc"
[ -z "$out" ]; expect "worktree, bare main: check-wiring is silent" $?
[ -f "$TMP/wt-b/.claude/agent-standards/CLAUDE.md" ]; expect "worktree, bare main: the submodule is populated" $?

# An unreachable submodule URL still warns, and still exits 0.
P=$(new_worktree_project wt-offline)
"${GIT[@]}" -C "$P" submodule deinit -q -f .claude/agent-standards
"${GIT[@]}" -C "$P" config submodule..claude/agent-standards.url "$TMP/nowhere"
"${GIT[@]}" -C "$P" worktree add -q "$TMP/wt-c" -b wt-c
out=$(CLAUDE_PROJECT_DIR="$TMP/wt-c" bash "$P/.claude/check-wiring.sh"); rc=$?
expect "worktree, no source: check-wiring exits 0" "$rc"
grep -q 'could not self-heal' <<<"$out"; expect "worktree, no source: it warns" $?
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0

# --- A project outside the convention is refused -----------------------------
mkdir -p "$TMP/other"
bash "$REPO/bin/install.sh" "$TMP/other" >/dev/null 2>&1; rc=$?
expect "outside: install exits 2" $((rc == 2 ? 0 : 1))

# --- This repo installs itself, with no submodule ----------------------------
S="$TMP/self"
mkdir -p "$S"
git -C "$REPO" ls-files -co --exclude-standard -z | tar -C "$REPO" --null -T - -cf - | tar -C "$S" -xf -
rm -rf "$S/.claude"
"${GIT[@]}" -C "$S" init -q -b main   # the session check warns on a folder with no git repository
bash "$S/bin/install.sh" "$S" >/dev/null; rc=$?
expect "self: install exits 0" "$rc"
bash "$S/bin/install.sh" --check "$S" >/dev/null; expect "self: --check passes after install" $?
[ "$(readlink "$S/.claude/hooks/vcs-guard.sh")" = "../../hooks/vcs-guard.sh" ]; expect "self: hook links into the root" $?
[ ! -e "$S/.claude/agent-standards.stamp" ]; expect "self: no stamp is written" $?
CLAUDE_PROJECT_DIR="$S" bash "$S/hooks/check-wiring.sh" --ci 2>/dev/null; expect "self: check-wiring --ci passes" $?
rm "$S/.claude/hooks/triage-loop-stop.sh"
out=$(CLAUDE_PROJECT_DIR="$S" bash "$S/hooks/check-wiring.sh" 2>&1); rc=$?
expect "self: a missing stop hook link is reported" $((rc == 0 && $(printf '%s' "$out" | grep -c 'triage-loop-stop.sh is missing') > 0 ? 0 : 1))
CLAUDE_PROJECT_DIR="$S" bash "$S/hooks/check-wiring.sh" --ci 2>/dev/null; rc=$?
expect "self: check-wiring --ci fails on the missing stop hook link, as for any hook" $((rc == 1 ? 0 : 1))
bash "$S/bin/install.sh" "$S" >/dev/null
rm "$S/.claude/hooks/vcs-guard.sh"
CLAUDE_PROJECT_DIR="$S" bash "$S/hooks/check-wiring.sh" --ci 2>/dev/null; rc=$?
expect "self: check-wiring --ci sees a dangling or missing link" $((rc == 1 ? 0 : 1))

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
