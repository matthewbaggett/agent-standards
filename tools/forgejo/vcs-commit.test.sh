#!/usr/bin/env bash
# Test table for the staged prose gate of vcs-commit.sh. A stub binary stands in for `vcs`. A stub
# `php` stands in for lint-prose-quality.php: it exits 1 when the staged blob of a Markdown file
# holds the word FINDING.
#
# Usage: tools/forgejo/vcs-commit.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.
set -euo pipefail

# shellcheck source=tools/forgejo/forgejo-test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/forgejo-test-lib.sh"
ft_init
ft_tools

cat >"$FT_WORK/vcs-stub" <<'STUB'
#!/usr/bin/env bash
echo "stub: $*"
STUB
chmod +x "$FT_WORK/vcs-stub"
export VCS_BIN="$FT_WORK/vcs-stub"

# The stub php reads the index the way the real lint does with --staged.
cat >"$FT_WORK/bin/php" <<'STUB'
#!/usr/bin/env bash
echo "php: $*" >>"$FT_WORK/php.log"
for f in $(git diff --cached --name-only -- '*.md'); do
  if git show ":$f" | grep -q FINDING; then
    echo "$f: line 1: a prose finding"
    exit 1
  fi
done
exit 0
STUB
chmod +x "$FT_WORK/bin/php"

repo="$FT_WORK/repo"
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name t
mkdir -p "$repo/bin"
: >"$repo/bin/lint-prose-quality.php"

commit() { ft_run "$1" vcs-commit.sh -C "$repo" -m "Add a file"; }

# A project with no .vale.ini has not adopted the lint.
printf 'FINDING\n' >"$repo/a.md"
git -C "$repo" add a.md
commit "no .vale.ini: the gate does nothing"
ft_eq "no .vale.ini exit 0" "$FT_RC" 0
ft_has "no .vale.ini reaches the binary" "$FT_OUT" "stub: git commit"

: >"$repo/.vale.ini"

commit "a staged finding refuses the commit"
ft_eq "finding exit 65" "$FT_RC" 65
ft_has "finding is printed" "$FT_OUT$FT_ERR" "a.md: line 1: a prose finding"
ft_lacks "finding does not reach the binary" "$FT_OUT" "stub: git commit"
ft_has "the lint runs against the index" "$(cat "$FT_WORK/php.log")" "--base"
ft_has "the lint reads --staged" "$(cat "$FT_WORK/php.log")" "--staged"

# A staged blob with no finding passes, even when the working tree holds one.
printf 'clean\n' >"$repo/a.md"
git -C "$repo" add a.md
printf 'FINDING\n' >"$repo/a.md"
commit "a clean staged blob passes"
ft_eq "clean blob exit 0" "$FT_RC" 0
ft_has "clean blob reaches the binary" "$FT_OUT" "stub: git commit"

# Staged files that are not Markdown skip the lint.
git -C "$repo" reset -q
git -C "$repo" checkout -q -- . 2>/dev/null || true
rm -f "$repo/a.md" "$FT_WORK/php.log"
printf 'FINDING\n' >"$repo/b.txt"
git -C "$repo" add b.txt
commit "a non-Markdown file skips the lint"
ft_eq "non-Markdown exit 0" "$FT_RC" 0
if [ -e "$FT_WORK/php.log" ]; then ft_bad "non-Markdown ran the lint"; else ft_ok; fi

# A missing lint script stops the commit.
git -C "$repo" reset -q
printf 'FINDING\n' >"$repo/c.md"
git -C "$repo" add c.md
rm "$repo/bin/lint-prose-quality.php"
commit "a missing lint script stops the commit"
ft_eq "missing lint exit 69" "$FT_RC" 69
ft_has "missing lint is named" "$FT_OUT$FT_ERR" "lint-prose-quality.php is missing"
ft_lacks "missing lint does not reach the binary" "$FT_OUT" "stub: git commit"

ft_summary
