#!/usr/bin/env bash
# Table test for scripts/check-pr-screenshots.sh, run against a throwaway git repo.
set -euo pipefail
here=$(cd -P -- "$(dirname -- "$0")" && pwd)
chk="$here/check-pr-screenshots.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/repo" && cd "$tmp/repo"
export GIT_CONFIG_GLOBAL=/dev/null
unset VISUAL_PATHS_RE UI_PATHS_FILE UI_PATHS_REQUIRED PR_BODY PR_LABELS PR_ASSET_COUNT
git init -q -b main . && git config user.email t@t && git config user.name t
echo a > README && git add . && git commit -qm base
fail=0

# topic <file>...: a branch off main that writes the files.
topic() {
  local f
  git checkout -q -B topic main
  for f in "$@"; do mkdir -p "$(dirname "$f")" && echo x >> "$f"; done
  git add -A && git commit -qm c --allow-empty
}
# expect <name> <exit> [base] [head]: run the check with the current environment.
expect() {
  local name=$1 want=$2 got=0
  "$chk" "${3:-main}" "${4:-topic}" >../out 2>&1 || got=$?
  if [ "$got" != "$want" ]; then echo "FAIL $name: want $want got $got"; sed 's/^/    /' ../out; fail=1; fi
}
# run <name> <exit> <changed file> <body> [asset count]
run() { topic "$3"; PR_BODY=$4 PR_ASSET_COUNT=${5:-0} expect "$1" "$2"; }

sha=0123456789abcdef0123456789abcdef01234567
url=https://git.grey.ooo/o/r
id=12345678-1234-1234-1234-123456789abc

# The Symfony default, with no declaration.
run 'backend exempt' 0 src/Foo.php ''
run 'tests exempt' 0 tests/AThing.php ''
run 'template, no proof' 1 app/templates/a.twig 'text only'
run 'empty description' 1 app/templates/a.twig ''
run 'flat assets' 1 assets/controllers/x_controller.js ''
run 'pinned image' 0 app/templates/b.twig "![x]($url/raw/commit/$sha/docs/a.png)"
run 'pinned media link' 0 app/templates/b.twig "![x]($url/media/commit/$sha/docs/a.webm)"
run 'branch image' 1 app/templates/c.twig "![x]($url/raw/branch/b/docs/a.png)"
run 'pinned non-image' 1 app/templates/c.twig "$url/raw/commit/$sha/docs/a.pngx"
run 'pinned swatch page' 0 app/templates/c.twig "[swatch]($url/src/commit/$sha/docs/swatches/menu.html)"
run 'pinned other page' 1 app/templates/c.twig "[page]($url/src/commit/$sha/docs/index.html)"
run 'embedded attachment' 0 app/templates/d.twig "![x]($url/attachments/$id)"
run 'img tag attachment' 0 app/templates/d.twig "<img src=\"/attachments/$id\">"
run 'plain attachment link' 1 app/templates/d.twig "[build log]($url/attachments/$id)"
run 'attached file' 0 app/templates/e.twig '' 2
run 'image in a comment' 1 app/templates/e.twig "<!-- ![x]($url/attachments/$id) -->"
run 'image in a code block' 1 app/templates/e.twig $'```\n![x](/attachments/'"$id"$')\n```'
run 'image in a code span' 1 app/templates/e.twig "\`![x](/attachments/$id)\`"

# The mark for a change a user cannot see.
run 'reason given' 0 app/templates/f.twig 'No visual change: renames a Twig variable only'
grep -q 'renames a Twig variable only' ../out || { echo 'FAIL reason is not printed'; fail=1; }
run 'bold reason, CRLF' 0 app/templates/f.twig $'Text.\r\n**No visual change:** renames one variable\r\n'
run 'no reason' 1 app/templates/f.twig 'No visual change:'
run 'one word' 1 app/templates/f.twig 'No visual change: refactor'
run 'placeholder' 1 app/templates/f.twig 'No visual change: <why, in three words>'
run 'reason hidden in comment' 1 app/templates/f.twig '<!-- No visual change: nobody can see this -->'
run 'reason on the next line' 1 app/templates/f.twig $'No visual change:\nrenames one variable only'
topic app/templates/g.twig
PR_LABELS=$'bug\nno-visual-change' expect 'label with no reason' 1
grep -q 'does not pass on its own' ../out || { echo 'FAIL no label hint'; fail=1; }

# Faults fail closed.
topic src/x
expect 'unknown base ref' 1 no-such-ref
got=0; "$chk" main >/dev/null 2>&1 || got=$?
[ "$got" = 64 ] || { echo "FAIL usage: got $got"; fail=1; }
UI_PATHS_REQUIRED=1 expect 'required, not declared' 1
topic src/x; VISUAL_PATHS_RE='^src/' expect 'env paths' 1
topic src/x; VISUAL_PATHS_RE='^ui/' UI_PATHS_REQUIRED=1 expect 'env paths satisfy required' 0

# The declaration file, first added by the pull request itself.
git checkout -q main
topic cmd/app/main.go
printf '# UI\n\n^cmd/\n!_test\\.go$\n' > .ui-paths && git add . && git commit -qm d
UI_PATHS_REQUIRED=1 expect 'declared at head' 1

# The declaration on main.
git checkout -q main
printf '# UI\n^cmd/\n\\.css$\n!_test\\.go$\n' > .ui-paths && git add . && git commit -qm d
run 'declared path' 1 cmd/app/main.go ''
run 'declared suffix' 1 theme/x.css ''
run 'excluded test' 0 cmd/app/main_test.go ''
run 'outside the declaration' 0 templates/a.twig ''
topic cmd/app/main.go
echo '^nothing/' > .ui-paths && git commit -qam weaken
expect 'a pull request cannot weaken its own declaration' 1
topic cmd/app/main.go
git rm -q .ui-paths && git commit -qm drop
expect 'nor delete it' 1
git checkout -q main
mkdir -p cmd && echo y > cmd/old.go && git add . && git commit -qm old
git checkout -q -B topic main && mkdir -p lib && git mv cmd/old.go lib/old.go && git commit -qm mv
expect 'move out of a UI path' 1
git checkout -q main && echo '^cmd/(' > .ui-paths && git commit -qam bad
topic cmd/app/main.go
expect 'broken rule' 1
grep -q 'not a valid regular expression' ../out || { echo 'FAIL broken rule message'; fail=1; }

[ "$fail" = 0 ] && echo "check-pr-screenshots: all rows pass"
exit "$fail"
