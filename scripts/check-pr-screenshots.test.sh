#!/usr/bin/env bash
# Table test for scripts/check-pr-screenshots.sh, run against a throwaway git repo.
set -euo pipefail
here=$(cd -P -- "$(dirname -- "$0")" && pwd)
chk="$here/check-pr-screenshots.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main . && git config user.email t@t && git config user.name t
echo a > README && git add . && git commit -qm base
fail=0
# run <name> <expected exit> <changed file> <body> <labels> <asset count>
run() {
  local name=$1 want=$2 file=$3 body=$4 labels=$5 assets=$6 got=0
  git checkout -q -B topic main && mkdir -p "$(dirname "$file")" && echo x > "$file"
  git add . && git commit -qm c
  PR_BODY=$body PR_LABELS=$labels PR_ASSET_COUNT=$assets "$chk" main topic >/dev/null 2>&1 || got=$?
  if [ "$got" != "$want" ]; then echo "FAIL $name: want $want got $got"; fail=1; fi
}
sha=0123456789abcdef0123456789abcdef01234567
run 'backend exempt' 0 src/Foo.php '' '' 0
run 'tests exempt' 0 tests/AThing.php '' '' 0
run 'template, no proof' 1 app/templates/a.twig 'text only' '' 0
run 'template, pinned image' 0 app/templates/b.twig "![x](https://git.grey.ooo/o/r/raw/commit/$sha/docs/a.png)" '' 0
run 'template, branch-pinned image' 1 app/templates/c.twig '![x](https://git.grey.ooo/o/r/raw/branch/b/docs/a.png)' '' 0
run 'template, attachment link' 0 app/templates/d.twig '![x](https://git.grey.ooo/attachments/12345678-1234-1234-1234-123456789abc)' '' 0
run 'template, api asset' 0 app/templates/e.twig '' '' 2
run 'template, escape label' 0 app/templates/f.twig '' $'bug\nno-visual-change' 0
run 'flat symfony assets' 1 assets/controllers/x_controller.js '' '' 0
[ "$fail" = 0 ] && echo "check-pr-screenshots: all rows pass"
exit "$fail"
