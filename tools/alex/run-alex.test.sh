#!/usr/bin/env bash
# Test table for tools/alex/run-alex.sh, for the alex step of tools/vale/lint-prose.sh, and for the
# rule that every CI job that runs the prose lint sets ALEX_ROOT.
#
# The alex cases use a fake alex, so they need no Docker and no npm install. The lint-prose.sh
# cases need Vale, jq, and git. The workflow cases need yq. Run this in the php8.5-tools image.
#
# Usage: tools/alex/run-alex.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.
set -euo pipefail

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE ALEX_ROOT ALEX_IMAGE

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
run="$here/run-alex.sh"
lint="$repo/tools/vale/lint-prose.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

check() { # name, expected exit code, expected text in the output, command...
  local name="$1" want="$2" text="$3"
  shift 3
  local out got=0
  out="$("$@" 2>&1)" || got=$?
  if [ "$got" = "$want" ] && grep -qF -- "$text" <<<"$out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s: exit %s (want %s), output:\n%s\n' "$name" "$got" "$want" "$out"
  fi
}

# A fake alex tree. The fake binary writes one report to STDERR, as vfile-reporter-json does. The
# report holds one finding for each rule in $2, a space-separated list of "source:ruleId".
fake_alex() { # dir, findings
  local dir="$1" findings="$2" messages="" f
  mkdir -p "$dir/node_modules/.bin" "$dir/node_modules/vfile-reporter-json"
  : >"$dir/node_modules/vfile-reporter-json/index.js"
  for f in $findings; do
    messages+="{\"line\":1,\"reason\":\"fake ${f#*:}\",\"actual\":\"word\",\"source\":\"${f%%:*}\",\"ruleId\":\"${f#*:}\"},"
  done
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\n[ -z "${FAKE_ALEX_ARGS:-}" ] || echo "args: $*" >&2\nprintf '"'"'[{"path":"x","messages":[%s]}]\\n'"'"' >&2\n' "${messages%,}" >"$dir/node_modules/.bin/alex"
  chmod +x "$dir/node_modules/.bin/alex"
}

printf 'The tool checks the file.\n' >"$work/clean.md"

check "no files exits 2" 2 "no files given" "$run"

mkdir "$work/empty"
check "ALEX_ROOT without alex exits 3" 3 "holds no alex" env ALEX_ROOT="$work/empty" "$run" "$work/clean.md"

fake_alex "$work/hit" "retext-equality:man-woman"
check "ALEX_ROOT runs that alex" 0 "args: --reporter=$work/hit/node_modules/vfile-reporter-json/index.js $work/clean.md" \
  env FAKE_ALEX_ARGS=1 ALEX_ROOT="$work/hit" "$run" "$work/clean.md"

# The Docker route probes once for many calls. A fake docker logs each call. With
# ALEX_PROBE_CACHE set, five runs make one image probe, one visibility probe, and five real runs.
if [ ! -x "$here/node_modules/.bin/alex" ]; then
  mkdir "$work/bin"
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\necho "$*" >>"$FAKE_DOCKER_LOG"\n' >"$work/bin/docker"
  chmod +x "$work/bin/docker"
  : >"$work/docker.log"
  for _ in 1 2 3 4 5; do
    env PATH="$work/bin:$PATH" FAKE_DOCKER_LOG="$work/docker.log" ALEX_PROBE_CACHE="$work/probe" \
      "$run" "$work/clean.md" 2>/dev/null || true
  done
  probes="$(grep -c '^image inspect' "$work/docker.log" || true)"
  calls="$(wc -l <"$work/docker.log" | tr -d ' ')"
  if [ "$probes" = 1 ] && [ "$calls" = 7 ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL docker probe once: %s probes (want 1), %s docker calls (want 7)\n' "$probes" "$calls"
  fi
else
  echo "SKIP the docker probe case: tools/alex/node_modules holds a real alex" >&2
fi

if command -v vale >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  cd "$repo"
  check "lint-prose.sh blocks on an alex finding" 1 "fake man-woman" env ALEX_ROOT="$work/hit" "$lint" "$work/clean.md"

  fake_alex "$work/noise" "retext-equality:just retext-profanities:dead"
  check "lint-prose.sh drops the noise rules" 0 "clean" env ALEX_ROOT="$work/noise" "$lint" "$work/clean.md"

  check "lint-prose.sh skips with a note when alex is missing" 0 "Skipping the inclusive-language check" \
    env ALEX_ROOT="$work/empty" "$lint" "$work/clean.md"
else
  echo "SKIP the lint-prose.sh cases: vale or jq is missing" >&2
fi

# Every job that runs a prose lint runs in the runner image, and sets ALEX_ROOT=/opt/alex. A job
# counts as a prose lint job when one of its run steps names lint-prose. ci.yml's vcs-guard job calls it through a test, but it needs perl, so it runs on the host (see the comment there).
if command -v yq >/dev/null 2>&1; then
  for wf in "$repo"/.github/workflows/*.yml; do
    name="$(basename "$wf")"
    jobs="$(yq -r '.jobs | to_entries | .[]
      | select(([.value.steps[]?.run // ""] | join("\n")) | test("lint-prose"))
      | .key + "\t" + (.value.container // "") + "\t" + (.value.env.ALEX_ROOT // "")' "$wf")"
    while IFS=$'\t' read -r job container alex_root; do
      [ -n "$job" ] || continue
      # The image may carry a digest pin (`@sha256:...`).
      if [[ "$container" == ghcr.io/matthewbaggett/act-runner:php8.5-tools@* || "$container" == ghcr.io/matthewbaggett/act-runner:php8.5-tools ]] && [ "$alex_root" = "/opt/alex" ]; then
        pass=$((pass + 1))
      else
        fail=$((fail + 1))
        printf 'FAIL %s job %s runs the prose lint without the runner image and ALEX_ROOT=/opt/alex (container=%s ALEX_ROOT=%s)\n' \
          "$name" "$job" "$container" "$alex_root"
      fi
    done <<<"$jobs"
  done
else
  echo "SKIP the workflow cases: yq is missing" >&2
fi

printf 'run-alex.test.sh: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
