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

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE ALEX_ROOT ALEX_IMAGE LEXI_BIN
# The alex cases below must not pick a lexi that sits on the PATH of the machine. The lexi cases
# set ALEX_ENGINE themselves.
export ALEX_ENGINE=alex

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

# The lexi route. A fake lexi prints its arguments on STDERR and exits 1, as lexi does for a finding.
cat >"$work/lexi" <<'FAKE'
#!/usr/bin/env bash
echo "lexi args: $*" >&2
exit 1
FAKE
chmod +x "$work/lexi"
mkdir "$work/lexibin"
cp "$work/lexi" "$work/lexibin/lexi"

# The vcs route. A fake vcs with a lexi verb answers `vcs lexi --version` and prints the arguments
# of any other `vcs lexi` call. An old vcs, as v0.0.10 is, exits 1 for any lexi call.
mkdir "$work/vcsbin" "$work/oldvcsbin"
cat >"$work/vcsbin/vcs" <<'FAKE'
#!/usr/bin/env bash
[ "$1" = lexi ] || exit 2
[ "${2:-}" = --version ] && exit 0
shift
echo "vcs lexi args: $*" >&2
exit 1
FAKE
printf '#!/usr/bin/env bash\necho "vcs: no verb" >&2\nexit 1\n' >"$work/oldvcsbin/vcs"
chmod +x "$work/vcsbin/vcs" "$work/oldvcsbin/vcs"
check "vcs lexi runs with --reporter=json in auto mode" 1 "vcs lexi args: --reporter=json $work/clean.md" \
  env ALEX_ENGINE=auto PATH="$work/vcsbin:/usr/bin:/bin" "$run" "$work/clean.md"
check "an old vcs with no lexi verb falls back to alex" 0 "args: --reporter=$work/hit/node_modules/vfile-reporter-json/index.js" \
  env ALEX_ENGINE=auto FAKE_ALEX_ARGS=1 PATH="$work/oldvcsbin:/usr/bin:/bin" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"
check "vcs lexi wins over a lexi on PATH" 1 "vcs lexi args:" \
  env ALEX_ENGINE=auto PATH="$work/vcsbin:$work/lexibin:/usr/bin:/bin" "$run" "$work/clean.md"
check "an old vcs with no lexi verb falls back to lexi on PATH" 1 "lexi args:" \
  env ALEX_ENGINE=auto PATH="$work/oldvcsbin:$work/lexibin:/usr/bin:/bin" "$run" "$work/clean.md"
check "LEXI_BIN wins over vcs lexi" 1 "lexi args: --reporter=json" \
  env ALEX_ENGINE=auto LEXI_BIN="$work/lexi" PATH="$work/vcsbin:/usr/bin:/bin" "$run" "$work/clean.md"
check "LEXI_BIN naming a missing file skips vcs lexi" 3 "no lexi found" \
  env ALEX_ENGINE=lexi LEXI_BIN="$work/nolexi" PATH="$work/vcsbin:/usr/bin:/bin" "$run" "$work/clean.md"

check "an unknown ALEX_ENGINE exits 2" 2 "must be alex, lexi, or auto" env ALEX_ENGINE=bogus "$run" "$work/clean.md"
check "LEXI_BIN runs lexi with --reporter=json" 1 "lexi args: --reporter=json $work/clean.md" \
  env ALEX_ENGINE=auto LEXI_BIN="$work/lexi" "$run" "$work/clean.md"
check "lexi on PATH runs when vcs has no lexi verb" 1 "lexi args: --reporter=json" \
  env ALEX_ENGINE=auto PATH="$work/oldvcsbin:$work/lexibin:/usr/bin:/bin" "$run" "$work/clean.md"
check "auto prefers lexi over ALEX_ROOT" 1 "lexi args:" \
  env ALEX_ENGINE=auto LEXI_BIN="$work/lexi" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"
check "auto falls back to alex when lexi is missing" 0 "args: --reporter=$work/hit/node_modules/vfile-reporter-json/index.js" \
  env ALEX_ENGINE=auto FAKE_ALEX_ARGS=1 LEXI_BIN="$work/nolexi" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"
check "ALEX_ENGINE=alex skips lexi" 0 "args: --reporter=$work/hit/node_modules/vfile-reporter-json/index.js" \
  env ALEX_ENGINE=alex FAKE_ALEX_ARGS=1 LEXI_BIN="$work/lexi" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"
check "ALEX_ENGINE=lexi runs lexi" 1 "lexi args:" \
  env ALEX_ENGINE=lexi LEXI_BIN="$work/lexi" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"
check "ALEX_ENGINE=lexi without lexi exits 3, with no fallback" 3 "no lexi found" \
  env ALEX_ENGINE=lexi LEXI_BIN="$work/nolexi" ALEX_ROOT="$work/hit" "$run" "$work/clean.md"

# The Docker route. A fake docker keeps its containers as directories in $FAKE_DOCKER_DIR and logs
# each call to $FAKE_DOCKER_LOG. Both routes print the same report, so a case compares findings.
if [ ! -x "$here/node_modules/.bin/alex" ]; then
  mkdir "$work/bin"
  cat >"$work/bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"$FAKE_DOCKER_LOG"
c="$FAKE_DOCKER_DIR/containers"
mkdir -p "$c"
report() {
  [ -z "${FAKE_DOCKER_WARN:-}" ] || echo "WARNING: The requested image's platform (linux/amd64) does not match the detected host platform (linux/arm64/v8) and no specific platform was requested" >&2
  echo '[{"path":"x","messages":[{"line":1,"reason":"fake","actual":"word","source":"s","ruleId":"fake-rule"}]}]' >&2
  exit 1
}
case "$1" in
  image | pull) exit 0 ;;
  info) echo "${FAKE_DOCKER_ARCH-aarch64}" ;;
  ps)
    fmt=0 scope="" args=("$@")
    for ((i = 0; i < ${#args[@]}; i++)); do
      [ "${args[i]}" != --format ] || fmt=1
      case "${args[i]}" in label=sw-agents.alex.scope=*) scope="${args[i]#label=sw-agents.alex.scope=}" ;; esac
    done
    for d in "$c"/*; do
      [ -d "$d" ] || continue
      [ -z "$scope" ] || [ "$(cat "$d/scope")" = "$scope" ] || continue
      if [ "$fmt" = 1 ]; then echo "$(basename "$d") $(cat "$d/owner")"; else basename "$d"; fi
    done
    ;;
  rm) rm -rf "$c/${*: -1}" ;;
  exec)
    name="" args=("$@")
    for ((i = 1; i < ${#args[@]}; i++)); do
      case "${args[i]}" in -e | -w) i=$((i + 1)) ;; *) name="${args[i]}" break ;; esac
    done
    if [ -n "${FAKE_DOCKER_FAIL_EXEC:-}" ] || [ ! -d "$c/$name" ]; then
      echo "Error response from daemon: fake exec failure" >&2
      exit 1
    fi
    report
    ;;
  run)
    if [[ " $* " == *" -d "* ]]; then
      [ -z "${FAKE_DOCKER_FAIL_START:-}" ] || { echo "fake start failure" >&2; exit 125; }
      args=("$@")
      for ((i = 1; i < ${#args[@]}; i++)); do
        case "${args[i]}" in
          --name) name="${args[i + 1]}" ;;
          sw-agents.alex.owner=*) owner="${args[i]#*=}" ;;
          sw-agents.alex.scope=*) scope="${args[i]#*=}" ;;
        esac
      done
      mkdir -p "$c/$name"
      echo "$owner" >"$c/$name/owner"
      echo "$scope" >"$c/$name/scope"
      echo "$name"
      exit 0
    fi
    [[ " $* " == *" test -e "* ]] && exit 0
    report
    ;;
esac
FAKE
  chmod +x "$work/bin/docker"
  fake_env=(env PATH="$work/bin:$PATH" FAKE_DOCKER_LOG="$work/docker.log" FAKE_DOCKER_DIR="$work/fd")
  fresh() { rm -rf "$work/fd" "$work"/probe*; mkdir -p "$work/fd/containers"; : >"$work/docker.log"; }
  left() { find "$work/fd/containers" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' '; }
  count() { grep -c "$1" "$work/docker.log" || true; }
  expect() { # name, got, want
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %s: got %s, want %s\n' "$1" "$2" "$3"; fi
  }

  # (i) Five calls in one scope start one container and make five execs.
  fresh
  for _ in 1 2 3 4 5; do "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>/dev/null || true; done
  expect "five calls start one container" "$(count '^run -d')" 1
  expect "five calls make five execs" "$(count '^exec')" 5
  expect "five calls probe the image once" "$(count '^image inspect')" 1
  expect "five calls leave the container up" "$(left)" 1
  # (ii) --stop removes it and the state.
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" --stop
  expect "stop removes the container" "$(left)" 0
  expect "stop removes the state files" "$(find "$work" -maxdepth 1 -name 'probe*' | wc -l | tr -d ' ')" 0

  # (iii) A parent that gets SIGTERM runs its trap and leaves no container.
  fresh
  cat >"$work/parent.sh" <<PARENT
#!/usr/bin/env bash
export ALEX_PROBE_CACHE="$work/probe"
trap '"$run" --stop' EXIT
trap 'exit 143' INT TERM HUP
echo \$\$ >"\$ALEX_PROBE_CACHE--owner"
"$run" "$work/clean.md" 2>/dev/null || true
sleep 20 &
wait
PARENT
  "${fake_env[@]}" bash "$work/parent.sh" &
  parent=$!
  for _ in $(seq 1 50); do [ "$(left)" = 0 ] || break; sleep 0.1; done
  expect "the parent started a container" "$(left)" 1
  kill -TERM "$parent"
  wait "$parent" 2>/dev/null || true
  expect "a killed parent leaves no container" "$(left)" 0
  pkill -f "sleep 20" 2>/dev/null || true

  # (iv) A start sweeps a container whose owner pid is dead and keeps one whose owner lives.
  fresh
  dead="$(sh -c 'echo $$')"
  mkdir -p "$work/fd/containers/stale" "$work/fd/containers/live"
  echo "$dead" >"$work/fd/containers/stale/owner"
  echo other >"$work/fd/containers/stale/scope"
  echo $$ >"$work/fd/containers/live/owner"
  echo other >"$work/fd/containers/live/scope"
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>/dev/null || true
  expect "a dead owner's container is swept" "$([ -d "$work/fd/containers/stale" ] && echo kept || echo gone)" gone
  expect "a live owner's container stays" "$([ -d "$work/fd/containers/live" ] && echo kept || echo gone)" kept
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" --stop

  # (v) A failed exec falls back to one run and returns the same findings.
  fresh
  want_out="$("${fake_env[@]}" "$run" "$work/clean.md" 2>&1 || true)"
  fresh
  got_out="$("${fake_env[@]}" FAKE_DOCKER_FAIL_EXEC=1 ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>&1 || true)"
  expect "a failed exec returns the same findings" "$got_out" "$want_out"
  expect "a failed exec falls back to a run" "$(count '^run --rm.*/node_modules/.bin/alex')" 1
  expect "a failed exec leaves no container" "$(left)" 0
  # A failed start falls back too, with nothing left behind.
  fresh
  got_out="$("${fake_env[@]}" FAKE_DOCKER_FAIL_START=1 ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>&1 || true)"
  expect "a failed start returns the same findings" "$got_out" "$want_out"
  expect "a failed start leaves no container" "$(left)" 0

  # (vi) With no scope, a call leaves no container and starts none.
  fresh
  "${fake_env[@]}" "$run" "$work/clean.md" 2>/dev/null || true
  expect "no scope starts no container" "$(count '^run -d')" 0
  expect "no scope leaves no container" "$(left)" 0

  # (vii) Each `docker run` pins the daemon's platform. A platform warning from Docker never
  # reaches the report, so the first line of STDERR is still the JSON array.
  fresh
  "${fake_env[@]}" "$run" "$work/clean.md" 2>/dev/null || true
  expect "run pins arm64 on an aarch64 daemon" "$(count '^run --rm.*--platform linux/arm64')" 2
  fresh
  "${fake_env[@]}" FAKE_DOCKER_ARCH=x86_64 "$run" "$work/clean.md" 2>/dev/null || true
  expect "run pins amd64 on an x86_64 daemon" "$(count '^run --rm.*--platform linux/amd64')" 2
  fresh
  "${fake_env[@]}" ALEX_PLATFORM=linux/s390x "$run" "$work/clean.md" 2>/dev/null || true
  expect "ALEX_PLATFORM overrides the daemon" "$(count '^run --rm.*--platform linux/s390x')" 2
  fresh
  "${fake_env[@]}" FAKE_DOCKER_ARCH= "$run" "$work/clean.md" 2>/dev/null || true
  expect "an unknown daemon platform sets no flag" "$(count '\-\-platform')" 0
  fresh
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>/dev/null || true
  expect "the scope container pins the platform" "$(count '^run -d.*--platform linux/arm64')" 1
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" --stop
  fresh
  got_out="$("${fake_env[@]}" FAKE_DOCKER_WARN=1 "$run" "$work/clean.md" 2>&1 || true)"
  expect "the warning is dropped, run" "$(grep -c "requested image's platform" <<<"$got_out" || true)" 0
  expect "the first line is the report, run" "${got_out:0:1}" "["
  fresh
  got_out="$("${fake_env[@]}" FAKE_DOCKER_WARN=1 ALEX_PROBE_CACHE="$work/probe" "$run" "$work/clean.md" 2>&1 || true)"
  expect "the first line is the report, exec" "${got_out:0:1}" "["
  expect "the warning is dropped, exec" "$(grep -c "requested image's platform" <<<"$got_out" || true)" 0
  "${fake_env[@]}" ALEX_PROBE_CACHE="$work/probe" "$run" --stop
else
  echo "SKIP the docker cases: tools/alex/node_modules holds a real alex" >&2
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
