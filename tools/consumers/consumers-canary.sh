#!/usr/bin/env bash
# Canary: would this agent-standards commit break a consumer?
#
# It reads the registry, picks a few active consumers, and clones each one. In each clone it
# puts this checkout at .claude/agent-standards as the new pin, then runs the two wiring checks:
#   .claude/agent-standards/hooks/check-wiring.sh --ci
#   .claude/agent-standards/bin/install.sh --check
# A real bump runs bin/install.sh first, to restamp and relink. So the canary does the same
# before the two checks. It runs each consumer a second time at its current pin, with no
# install, to learn whether the consumer was already broken. See docs/Topics/Consumers.md.
#
# A consumer is judged by the exit status of each check and by its stderr. A check that exits
# non-zero is a failure. A check that exits 0 and writes to stderr is a warning. The script
# names both, so it works whether or not `--ci` warns on drift.
#
# Verdict of one consumer:
#   ok       both checks pass at the new pin, with no warning
#   warn     both checks pass at the new pin, and one wrote to stderr
#   breaks   a check fails at the new pin, and the consumer passed at its current pin
#   broken   a check fails at the new pin, and it failed at the current pin too. The change
#            is not to blame, so this does not fail the job.
#   unknown  a check fails at the new pin, and the current pin could not be tested
#   skipped  the clone failed. The job names it and goes on.
# Exit 0 when no consumer `breaks` or is `unknown`. Exit 1 otherwise.
#
# Picking: the script takes COUNT consecutive rows of the active, unarchived consumers. The
# start row comes from the new pin, so each commit tests a different set and the whole registry
# gets covered over time.
#
# Environment:
#   CONSUMER_TOKEN        token that reads the consumer repos. Optional for public repos.
#   CONSUMER_CLONE_BASE   clone URL prefix. Default: https://git.grey.ooo. A clone URL is
#                         <base>/<repo>.git.
#
# Usage: consumers-canary.sh [--registry <file>] [--count <n>] [--pin <sha>] [--source <dir>]
#                            [--only owner/name]
# Exit 0  = no consumer breaks.
# Exit 1  = at least one consumer breaks, or could not be judged.
# Exit 64 = usage error.
# Exit 69 = a tool is missing.

set -uo pipefail

# A git hook runs with GIT_DIR and its siblings set. They make every `git -C <dir>` read the
# repository that runs the hook.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SOURCE="$(cd "$HERE/../.." && pwd -P)"
REGISTRY="$SOURCE/docs/consumers/registry.tsv"
COUNT=3
PIN=""
ONLY=""
BASE=${CONSUMER_CLONE_BASE:-https://git.grey.ooo}

while [ $# -gt 0 ]; do
  case $1 in
    --registry) REGISTRY=${2:?--registry needs a file}; shift 2 ;;
    --count) COUNT=${2:?--count needs a number}; shift 2 ;;
    --pin) PIN=${2:?--pin needs a commit}; shift 2 ;;
    --source) SOURCE=$(cd "${2:?--source needs a directory}" && pwd -P) || exit 64; shift 2 ;;
    --only) ONLY=${2:?--only needs owner/name}; shift 2 ;;
    -h | --help) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "consumers-canary: unknown argument: $1" >&2; exit 64 ;;
  esac
done

case $COUNT in '' | *[!0-9]*) echo "consumers-canary: --count must be a number" >&2; exit 64 ;; esac
[ -f "$REGISTRY" ] || { echo "consumers-canary: no registry at $REGISTRY" >&2; exit 64; }
for t in git jq cksum; do
  command -v "$t" >/dev/null 2>&1 || { echo "consumers-canary: $t is not installed" >&2; exit 69; }
done
[ -n "$PIN" ] || PIN=$(git -C "$SOURCE" rev-parse HEAD) || exit 64
PIN=$(git -C "$SOURCE" rev-parse --verify "$PIN^{commit}") || { echo "consumers-canary: no such commit: $PIN" >&2; exit 64; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# --- Pick ------------------------------------------------------------------
# Columns: repo branch archived path first_seen status. The header row has no `active` status.
ROWS="$WORK/rows"
awk -F'\t' -v only="$ONLY" '$6 == "active" && $3 != "true" && (only == "" || $1 == only)' "$REGISTRY" >"$ROWS"
TOTAL=$(grep -c . "$ROWS" || true)
if [ "$TOTAL" -eq 0 ]; then
  echo "consumers-canary: no active consumer in $REGISTRY. Nothing to test." >&2
  exit 0
fi
[ "$COUNT" -gt "$TOTAL" ] && COUNT=$TOTAL
START=$(( $(printf '%s' "$PIN" | cksum | awk '{print $1}') % TOTAL ))
PICKED="$WORK/picked"
: >"$PICKED"
i=0
while [ "$i" -lt "$COUNT" ]; do
  sed -n "$(( (START + i) % TOTAL + 1 ))p" "$ROWS" >>"$PICKED"
  i=$((i + 1))
done
echo "consumers-canary: pin ${PIN:0:9}, testing $COUNT of $TOTAL active consumers" >&2

# --- Helpers ---------------------------------------------------------------
# clone <repo> <branch> <dir>: a shallow clone with no submodule. The token travels in a header,
# never in the URL, so no error message or log line carries it.
clone() {
  local auth=()
  [ -n "${CONSUMER_TOKEN:-}" ] && auth=(-c "http.extraHeader=Authorization: token $CONSUMER_TOKEN")
  GIT_TERMINAL_PROMPT=0 git "${auth[@]}" clone --quiet --depth 1 --branch "$2" "$BASE/$1.git" "$3" 2>"$WORK/clone.err"
}

# place <dir> <path> <sha>: replace the submodule path with a clone of SOURCE at <sha>.
place() {
  rm -rf "${1:?}/$2"
  git clone --quiet --no-checkout "$SOURCE" "$1/$2" 2>>"$WORK/place.err" &&
    git -C "$1/$2" checkout --quiet --detach "$3" 2>>"$WORK/place.err"
}

# run_checks <dir> <path> <out-prefix>: run both checks. It writes <prefix>.ci.{out,err,rc} and
# <prefix>.inst.{out,err,rc}. It returns 0 when both exit 0.
run_checks() {
  local dir=$1 path=$2 p=$3 rc=0
  (cd "$dir" && "$path/hooks/check-wiring.sh" --ci >"$p.ci.out" 2>"$p.ci.err"; echo $? >"$p.ci.rc")
  (cd "$dir" && "$path/bin/install.sh" --check >"$p.inst.out" 2>"$p.inst.err"; echo $? >"$p.inst.rc")
  [ "$(cat "$p.ci.rc")" -eq 0 ] || rc=1
  [ "$(cat "$p.inst.rc")" -eq 0 ] || rc=1
  return $rc
}

# report <prefix>: print each failed check and each stderr line, indented.
report() {
  local p=$1 c
  for c in ci inst; do
    local name="check-wiring.sh --ci"
    [ "$c" = inst ] && name="install.sh --check"
    local rc; rc=$(cat "$p.$c.rc")
    if [ "$rc" -ne 0 ]; then
      echo "    $name exited $rc"
      cat "$p.$c.out" "$p.$c.err" | head -30 | sed 's/^/      /'
    elif [ -s "$p.$c.err" ]; then
      echo "    $name warned:"
      head -30 "$p.$c.err" | sed 's/^/      /'
    fi
  done
}

# --- Test each consumer ----------------------------------------------------
BREAKS=0 UNKNOWN=0 WARN=0 OK=0 BROKEN=0 SKIPPED=0
SUMMARY="$WORK/summary"
: >"$SUMMARY"
n=0
while IFS=$'\t' read -r repo branch _archived path _seen _status; do
  n=$((n + 1))
  d="$WORK/c$n"
  echo "== $repo ($branch)"
  if ! clone "$repo" "$branch" "$d"; then
    echo "  skipped: clone failed: $(head -c 300 "$WORK/clone.err" | tr '\n' ' ')"
    printf '%s\tskipped\n' "$repo" >>"$SUMMARY"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi

  # Before: the consumer as it stands, at its current pin, with no install.
  old=$(git -C "$d" ls-tree HEAD -- "$path" | awk '$2 == "commit" {print $3}')
  before=unknown
  if [ -n "$old" ] && git -C "$SOURCE" cat-file -e "$old^{commit}" 2>/dev/null && place "$d" "$path" "$old"; then
    if run_checks "$d" "$path" "$WORK/before$n"; then before=pass; else before=fail; fi
  fi

  # After: the new pin, then the install a real bump runs, then the two checks.
  if ! place "$d" "$path" "$PIN"; then
    echo "  skipped: could not place the new pin: $(head -c 300 "$WORK/place.err")"
    printf '%s\tskipped\n' "$repo" >>"$SUMMARY"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi
  (cd "$d" && "$path/bin/install.sh" >"$WORK/apply$n.out" 2>"$WORK/apply$n.err"; echo $? >"$WORK/apply$n.rc")
  if run_checks "$d" "$path" "$WORK/after$n"; then
    if [ -s "$WORK/after$n.ci.err" ] || [ -s "$WORK/after$n.inst.err" ]; then
      echo "  warn: passes, with output on stderr"
      report "$WORK/after$n"
      printf '%s\twarn\n' "$repo" >>"$SUMMARY"
      WARN=$((WARN + 1))
    else
      echo "  ok"
      printf '%s\tok\n' "$repo" >>"$SUMMARY"
      OK=$((OK + 1))
    fi
    continue
  fi

  if [ "$(cat "$WORK/apply$n.rc")" -ne 0 ]; then
    echo "    install.sh exited $(cat "$WORK/apply$n.rc")"
    cat "$WORK/apply$n.out" "$WORK/apply$n.err" | head -30 | sed 's/^/      /'
  fi
  case $before in
    pass)    verdict=breaks;  BREAKS=$((BREAKS + 1)) ;;
    fail)    verdict=broken;  BROKEN=$((BROKEN + 1)) ;;
    *)       verdict=unknown; UNKNOWN=$((UNKNOWN + 1)) ;;
  esac
  echo "  $verdict (at its current pin: $before)"
  report "$WORK/after$n"
  printf '%s\t%s\n' "$repo" "$verdict" >>"$SUMMARY"
done <"$PICKED"

# --- Summary ---------------------------------------------------------------
echo
echo "consumers-canary: pin ${PIN:0:9}"
awk -F'\t' '{printf "  %-8s %s\n", $2, $1}' "$SUMMARY"
echo "consumers-canary: $OK ok, $WARN warn, $BREAKS breaks, $BROKEN broken, $UNKNOWN unknown, $SKIPPED skipped" >&2
if [ "$BREAKS" -gt 0 ]; then
  echo "This change would break:" >&2
  awk -F'\t' '$2 == "breaks" {print "  " $1}' "$SUMMARY" >&2
fi
[ "$BREAKS" -eq 0 ] && [ "$UNKNOWN" -eq 0 ]
