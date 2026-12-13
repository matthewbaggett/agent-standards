#!/usr/bin/env bash
# Table test for scripts/check-changelog.sh, run against a throwaway git repo.
# shellcheck disable=SC2016,SC2329 # Backticks in table rows. The rows call the setups by name.
set -euo pipefail
# A git hook sets these. Without the unset, `git init` below rewrites the real repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
here=$(cd -P -- "$(dirname -- "$0")" && pwd)
chk="$here/check-changelog.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main . && git config user.email t@t && git config user.name t
mkdir -p skills/old-skill && echo base > skills/old-skill/SKILL.md
cat > CHANGELOG.md <<'EOF'
# Changelog

Intro.

## 2026-12-01 - Older entry

**Action.** Do a thing.
EOF
echo '| `old-skill` | Does a thing. |' > README.md
git add . && git commit -qm base
fail=0

entry='## 2026-12-09 - New entry

**No action.** Something changed.

'
# add_entry <heading-and-body> : put it above the first entry
add_entry() {
  E="$1" awk '/^## / && !done { printf "%s", ENVIRON["E"]; done = 1 } { print }' CHANGELOG.md > c.new && mv c.new CHANGELOG.md
}
# run <name> <expected exit> <labels> <branch> <setup function>
run() {
  local name=$1 want=$2 labels=$3 branch=$4 setup=$5 got=0
  git checkout -q -B topic main
  "$setup"
  git add . && git commit -qm c
  PR_LABELS=$labels PR_BRANCH=$branch "$chk" main topic >/dev/null 2>&1 || got=$?
  if [ "$got" != "$want" ]; then echo "FAIL $name: want $want got $got"; fail=1; fi
}

s_docs_only()      { mkdir -p docs; echo x > docs/A.md; }
s_test_only()      { mkdir -p hooks; echo x > hooks/a.test.sh; }
s_hook()           { mkdir -p hooks; echo x > hooks/a.sh; }
s_hook_entry()     { s_hook; add_entry "$entry"; }
s_hook_typofix()   { s_hook; sed -i.bak 's/Do a thing/Do the thing/' CHANGELOG.md; rm -f CHANGELOG.md.bak; }
s_gomod()          { mkdir -p tools; echo x > tools/go.mod; }
s_root_claude()    { echo x > CLAUDE.md; }
s_bad_heading()    { s_hook; add_entry $'## Today - New\n\n**Action.** x.\n\n'; }
s_no_action_line() { s_hook; add_entry $'## 2026-12-09 - New\n\nSome prose.\n\n'; }
s_old_top()        { s_hook; add_entry $'## 2026-11-01 - Old news\n\n**Action.** x.\n\n'; }
s_action_colon()   { s_hook; add_entry $'## 2026-12-09 - New\n\n**Action: optional.** x.\n\n'; }
s_skill_no_row()   { mkdir -p skills/new-one; echo x > skills/new-one/SKILL.md; add_entry "$entry"; }
s_skill_row()      { mkdir -p skills/new-one; echo x > skills/new-one/SKILL.md; add_entry "$entry"; echo '| `new-one` | Does it. |' >> README.md; }
s_skill_edit()     { echo more >> skills/old-skill/SKILL.md; add_entry "$entry"; }

run 'docs only'                   0 ''             ''            s_docs_only
run 'test file only'              0 ''             ''            s_test_only
run 'hook, no entry'              1 ''             ''            s_hook
run 'hook, with entry'            0 ''             ''            s_hook_entry
run 'hook, typo fix is no entry'  1 ''             ''            s_hook_typofix
run 'hook, escape label'          0 $'bug\nno-changelog' ''      s_hook
run 'hook, renovate branch'       0 ''             renovate/x    s_hook
run 'go.mod only'                 0 ''             ''            s_gomod
run 'root CLAUDE.md, no entry'    1 ''             ''            s_root_claude
run 'bad heading'                 1 ''             ''            s_bad_heading
run 'no action line'              1 ''             ''            s_no_action_line
run 'new entry below old top'     1 ''             ''            s_old_top
run 'Action: optional form'       0 ''             ''            s_action_colon
run 'new skill, no README row'    1 ''             ''            s_skill_no_row
run 'new skill, README row'       0 ''             ''            s_skill_row
run 'skill dir edited, not new'   0 ''             ''            s_skill_edit

[ "$fail" = 0 ] && echo "check-changelog: all rows pass"
exit "$fail"
