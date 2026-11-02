#!/usr/bin/env bash
# Test table for scripts/check-pipeline-docs.sh.
#
# Usage: scripts/check-pipeline-docs.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.
# The backticks in the test text are literal Markdown, not command substitution.
# shellcheck disable=SC2016
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/check-pipeline-docs.sh"
pass=0
fail=0

# expect <description> <want exit> <want output substring> <exit> <output>
check() {
  local desc=$1 want_rc=$2 want_out=$3 rc=$4 out=$5
  if [ "$rc" -eq "$want_rc" ] && { [ -z "$want_out" ] || grep -qF -- "$want_out" <<<"$out"; }; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: exit %s, %s\n  got:  exit %s, %s\n' "$desc" "$want_rc" "$want_out" "$rc" "$out"
  fi
}

# diff <description> <want exit> <want substring> <changed file>...
diff_case() {
  local desc=$1 want_rc=$2 want_out=$3 out rc
  shift 3
  out=$(printf '%s\n' "$@" | "$script" diff 2>&1) && rc=0 || rc=$?
  check "$desc" "$want_rc" "$want_out" "$rc" "$out"
}

diff_case "a workflow change with no doc change fails" 1 "ci.yml changed" .github/workflows/ci.yml
diff_case "a workflow change with the combined doc passes" 0 "every changed workflow" .github/workflows/ci.yml docs/CI-Pipelines.md
diff_case "a workflow change with its own doc passes" 0 "every changed workflow" .github/workflows/ci.yml docs/ci/ci.md
diff_case "the doc of another workflow does not count" 1 "ci.yml changed" .github/workflows/ci.yml docs/ci/other.md
diff_case "a doc change alone passes" 0 "" docs/CI-Pipelines.md
diff_case "a change with no workflow passes" 0 "" README.md scripts/x.sh
diff_case "a .yaml workflow is checked too" 1 "deploy.yaml changed" .github/workflows/deploy.yaml
diff_case "two workflows, one with no doc, fail" 1 "b.yml changed" .github/workflows/a.yml .github/workflows/b.yml docs/ci/a.md
diff_case "a file outside .github/workflows is not a workflow" 0 "" templates/workflows/restamp.yml

# A git repository for the git-based diff and the drift cases.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q -b main
git -C "$tmp" config user.email t@example.test
git -C "$tmp" config user.name test
mkdir -p "$tmp/.github/workflows" "$tmp/docs"
cat >"$tmp/.github/workflows/ci.yml" <<'EOF'
name: CI
on: [push]
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
  test: # a comment
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
EOF
cat >"$tmp/docs/CI-Pipelines.md" <<'EOF'
# CI pipelines
`.github/workflows/ci.yml` has `lint` and `test`.
EOF
git -C "$tmp" add -A
git -C "$tmp" commit -q -m base
git -C "$tmp" switch -q -c topic
echo "# change" >>"$tmp/.github/workflows/ci.yml"
git -C "$tmp" commit -q -am "change a workflow"

out=$(cd "$tmp" && "$script" diff main HEAD 2>&1) && rc=0 || rc=$?
check "git diff: a workflow change alone fails" 1 "ci.yml changed" "$rc" "$out"

echo "more" >>"$tmp/docs/CI-Pipelines.md"
git -C "$tmp" commit -q -am "change the doc"
out=$(cd "$tmp" && "$script" diff main HEAD 2>&1) && rc=0 || rc=$?
check "git diff: a workflow change with its doc passes" 0 "every changed workflow" "$rc" "$out"

# drift
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a true doc has no drift" 0 "no workflow doc drifted" "$rc" "$out"

cat >>"$tmp/.github/workflows/ci.yml" <<'EOF'
  deploy:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
EOF
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a job the doc lacks drifts" 1 'doc lacks job `deploy`' "$rc" "$out"
check "drift: the line names the workflow and the doc" 1 "$(printf '.github/workflows/ci.yml\tdocs/CI-Pipelines.md')" "$rc" "$out"

cp "$tmp/.github/workflows/ci.yml" "$tmp/.github/workflows/extra.yml"
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a workflow the doc never names drifts" 1 "doc does not name the workflow file" "$rc" "$out"

mkdir -p "$tmp/docs/ci"
printf '# Extra\n`.github/workflows/extra.yml` has `lint`, `test`, and `deploy`.\n' >"$tmp/docs/ci/extra.md"
printf '`.github/workflows/ci.yml` has `lint`, `test`, and `deploy`.\n' >"$tmp/docs/CI-Pipelines.md"
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a per-workflow doc and a combined doc both pass" 0 "no workflow doc drifted" "$rc" "$out"

printf 'See `.github/workflows/gone.yml`.\n' >>"$tmp/docs/ci/extra.md"
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a doc that names a missing workflow drifts" 1 "doc names a workflow file that does not exist" "$rc" "$out"

rm "$tmp/docs/ci/extra.md" "$tmp/docs/CI-Pipelines.md"
out=$("$script" drift "$tmp" 2>&1) && rc=0 || rc=$?
check "drift: a workflow with no doc drifts" 1 "no doc" "$rc" "$out"

out=$("$script" bogus 2>&1) && rc=0 || rc=$?
check "an unknown mode is a usage error" 64 "usage:" "$rc" "$out"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
