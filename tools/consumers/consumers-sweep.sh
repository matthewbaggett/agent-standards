#!/usr/bin/env bash
# Check each registered consumer: is agent-standards on the latest pin, and is it fully installed?
#
# Answers: which consumers lag, and which have a half install? See docs/Topics/Consumers.md.
# It reads the registry that consumers-scan.sh writes. It reads each consumer through the API.
# It clones nothing and changes nothing.
#
# Output, tab-separated, one row for each active and unarchived consumer, with a header row:
#   repo      owner/name
#   pin       the first 9 characters of the gitlink commit, or `none`
#   behind    how many commits the pin lags the agent-standards default branch. `?` when the
#             compare call fails, for example when the pin commit was force-pushed away.
#   stamp     ok when .claude/agent-standards.stamp equals the pin. stale when it differs.
#             missing when the file is absent.
#   hooks     how many expected .claude/hooks entries are not a symlink. 0 is a full set.
#   wiring    ok when .claude/check-wiring.sh and .claude/settings.json both exist. Else missing.
#   restamp   ok when .github/workflows/restamp-agent-standards.yml equals the template. missing
#             or stale otherwise. n/a when the consumer has no .github/workflows folder.
#   ci        ok when a workflow checks out with `submodules: true` and runs
#             `check-wiring.sh --ci`. Else no-submodules, no-step, or none (neither). n/a when the
#             consumer has no workflow besides the restamp one.
#   verdict   ok, behind, incomplete, or unreadable. incomplete beats behind. A restamp or ci
#             fault is incomplete. unreadable means that the read of the consumer's branch failed,
#             most often because the token has no access. Each other column of that row is `?`,
#             and own is 0.
#   own       how many paths .claude/own-copies lists. 0 when the file is absent. An own copy is
#             a path the installer leaves alone, so the owner reviews it. It never changes the
#             verdict.
# The last stderr line is a count: `consumers: N ok, N behind, N incomplete`. It ends with
# `, N unreadable` when a consumer is unreadable.
#
# The hook list below mirrors the symlink table in the header of bin/install.sh. The exact test is
# `bin/install.sh --check` in a checkout, which also reads settings.json keys. This script is the
# cheap, remote half. A `behind` or `incomplete` row names the repo to run it in.
#
# Tool: `tea api` with the login named by TEA_LOGIN, then `curl --netrc`. The script prints
# `consumers: tool=<x>` on stderr.
#
# Usage: consumers-sweep.sh [--registry <file>] [--repo owner/name] [--ci-gaps] [--own-copies]
#   --ci-gaps     print only the rows with a restamp or ci fault, and the unreadable rows. The
#                 hourly checklist uses it.
#   --own-copies  after the table, print a blank line, then a second table with the header
#                 `repo path reason` and one row for each listed own copy. The first table
#                 keeps all its rows.
# Exit 0  = every consumer is ok.
# Exit 1  = at least one consumer is behind, incomplete, or unreadable, or a call failed. With
#           --ci-gaps, only a restamp or ci fault and an unreadable consumer count.
# Exit 64 = usage error.
# Exit 69 = no usable tool.

set -euo pipefail

HOST=${FORGEJO_HOST:-https://git.grey.ooo}
# The other scripts take a bare host name in FORGEJO_HOST. This one builds URLs, so add the scheme.
case $HOST in http://* | https://*) ;; *) HOST=https://$HOST ;; esac
SELF_REPO=${AGENT_STANDARDS_REPO:-Grey.ooo/agent-standards}
REGISTRY="$(dirname "${BASH_SOURCE[0]}")/../../docs/consumers/registry.tsv"
ONLY=""
GAPS=0
OWNS=0
OWN_ROWS=""
TEMPLATE="$(dirname "${BASH_SOURCE[0]}")/../../templates/workflows/restamp-agent-standards.yml"
RENDER="$(dirname "${BASH_SOURCE[0]}")/../../bin/render-workflow.sh"

# The recommended baseline from bin/install.sh. Each one is a symlink in .claude/hooks/.
EXPECTED_HOOKS="vcs-guard.sh check-local-credentials.sh check-workroot-branch.sh triage-loop-stop.sh
parallel-skills.sh heal-main.sh refresh-main.sh reap-stacks.sh headroom.sh stop-stack.sh
worktree-create.sh worktree-remove.sh worktree-fleet.sh worktree-common.sh project-state.sh
run-late-checklists.sh"

while [ $# -gt 0 ]; do
  case $1 in
    --registry) REGISTRY=${2:?--registry needs a file}; shift 2 ;;
    --ci-gaps) GAPS=1; shift ;;
    --own-copies) OWNS=1; shift ;;
    --repo) ONLY=${2:?--repo needs owner/name}; shift 2 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "consumers-sweep: unknown argument: $1" >&2; exit 64 ;;
  esac
done

[ -f "$REGISTRY" ] || { echo "consumers-sweep: no registry at $REGISTRY. Run consumers-scan.sh." >&2; exit 64; }
command -v jq >/dev/null 2>&1 || { echo "consumers-sweep: jq is not installed" >&2; exit 69; }

TOOL=""
if command -v tea >/dev/null 2>&1 && tea api ${TEA_LOGIN:+-l "$TEA_LOGIN"} /user >/dev/null 2>&1; then
  TOOL=tea
elif command -v curl >/dev/null 2>&1; then
  TOOL=curl
else
  echo "consumers-sweep: neither tea nor curl is usable" >&2
  exit 69
fi
echo "consumers: tool=$TOOL" >&2

# api <path>: print the response body. A non-2xx answer is a failed call. `tea api` exits 0 on a
# 404, so the status line of `-i` decides.
api() {
  if [ "$TOOL" = tea ]; then
    local out code
    out=$(tea api -i ${TEA_LOGIN:+-l "$TEA_LOGIN"} "$1" 2>&1) || return 1
    code=$(head -n 1 <<<"$out" | awk '{print $2}')
    case $code in 2??) ;; *) return 1 ;; esac
    awk 'body { print } /^\r?$/ { body = 1 }' <<<"$out"
  else
    # A CI runner has no netrc. It sets VCS_TOKEN, so send that as the credential.
    if [ -n "${VCS_TOKEN:-}" ]; then
      curl -fsS -H "Authorization: token $VCS_TOKEN" "$HOST/api/v1$1" 2>/dev/null
    else
      curl -fsS --netrc "$HOST/api/v1$1" 2>/dev/null
    fi
  fi
}

self_branch=$(api "/repos/$SELF_REPO" | jq -r .default_branch)
latest=$(api "/repos/$SELF_REPO/branches/$self_branch" | jq -r .commit.id)
[ -n "$latest" ] && [ "$latest" != null ] || { echo "consumers-sweep: can't read $SELF_REPO" >&2; exit 1; }

printf 'repo\tpin\tbehind\tstamp\thooks\twiring\trestamp\tci\tverdict\town\n'

ok=0 behind_n=0 bad=0 gap_n=0 unread_n=0
while IFS=$'\t' read -r repo branch archived path _ status; do
  [ "$status" = active ] && [ "$archived" = false ] || continue
  [ -z "$ONLY" ] || [ "$repo" = "$ONLY" ] || continue

  # Can the token read this consumer? Every read below takes a failed call as an absent file. So
  # an unreadable consumer would look like one with no workflow, and --ci-gaps would drop it.
  if ! api "/repos/$repo/branches/$branch" >/dev/null; then
    unread_n=$((unread_n + 1))
    printf '%s\t?\t?\t?\t?\t?\t?\t?\tunreadable\t0\n' "$repo"
    continue
  fi

  # The pin: the gitlink commit of the submodule path.
  pin=$(api "/repos/$repo/contents/$path?ref=$branch" | jq -r 'select(.type == "submodule") | .sha' 2>/dev/null || true)
  [ -n "$pin" ] || pin=none

  behind='?'
  if [ "$pin" = none ]; then
    behind='?'
  elif [ "$pin" = "$latest" ]; then
    behind=0
  elif cmp=$(api "/repos/$SELF_REPO/compare/$pin...$latest"); then
    behind=$(jq -r '.total_commits // "?"' <<<"$cmp")
  fi

  stamp=missing
  if st=$(api "/repos/$repo/raw/.claude/agent-standards.stamp?ref=$branch"); then
    st=$(tr -d '[:space:]' <<<"$st")
    if [ "$st" = "$pin" ]; then stamp=ok; else stamp=stale; fi
  fi

  # Count the expected hooks that are not a symlink.
  missing=0
  if listing=$(api "/repos/$repo/contents/.claude/hooks?ref=$branch"); then
    links=$(jq -r '.[] | select(.type == "symlink") | .name' <<<"$listing")
  else
    links=""
  fi
  for h in $EXPECTED_HOOKS; do
    grep -qx "$h" <<<"$links" || missing=$((missing + 1))
  done

  wiring=ok
  api "/repos/$repo/raw/.claude/check-wiring.sh?ref=$branch" >/dev/null || wiring=missing
  api "/repos/$repo/raw/.claude/settings.json?ref=$branch" >/dev/null || wiring=missing

  # The own copies: one `path reason` entry on each line. Blank lines and # lines are ignored. This
  # reads the list the way bin/install.sh does.
  own=0
  if list=$(api "/repos/$repo/raw/.claude/own-copies?ref=$branch"); then
    while IFS= read -r line || [ -n "$line" ]; do
      line=${line%$'\r'}
      case $line in '' | '#'* | [[:space:]]*'#'*) continue ;; esac
      read -r opath oreason <<<"$line"
      [ -n "$opath" ] || continue
      own=$((own + 1))
      OWN_ROWS+=$(printf '%s\t%s\t%s' "$repo" "$opath" "${oreason:--}")$'\n'
    done <<<"$list"
  fi

  # The restamp job and the wiring check in CI. See bin/install.sh, section 2b and 2c.
  restamp=n/a ci=n/a
  if wfs=$(api "/repos/$repo/contents/.github/workflows?ref=$branch"); then
    restamp=missing
    # The project's actions address, read as bin/install.sh reads it. The template is rendered with
    # it, so a copy that names a mirror counts as current. A bad address leaves the raw template.
    actions_url=$(api "/repos/$repo/raw/.claude/actions-url?ref=$branch" 2>/dev/null | grep -v -E '^[[:space:]]*(#|$)' | head -n 1 | tr -d '[:space:]' || true)
    want=$("$RENDER" "$TEMPLATE" "$actions_url" 2>/dev/null || cat "$TEMPLATE")
    other=0 has_sub=0 has_step=0
    for f in $(jq -r '.[] | select(.type == "file") | .name | select(test("\\.ya?ml$"))' <<<"$wfs"); do
      body=$(api "/repos/$repo/raw/.github/workflows/$f?ref=$branch") || continue
      if [ "$f" = restamp-agent-standards.yml ]; then
        if [ "$body" = "$want" ]; then restamp=ok; else restamp=stale; fi
        continue
      fi
      other=1
      grep -Eq 'submodules:[[:space:]]*(true|recursive)' <<<"$body" && has_sub=1
      grep -q 'check-wiring\.sh --ci' <<<"$body" && has_step=1
    done
    if [ "$other" -eq 1 ]; then
      if [ "$has_sub" -eq 1 ] && [ "$has_step" -eq 1 ]; then ci=ok
      elif [ "$has_sub" -eq 1 ]; then ci=no-step
      elif [ "$has_step" -eq 1 ]; then ci=no-submodules
      else ci=none; fi
    fi
  fi
  ci_fault=0
  case $restamp in missing | stale) ci_fault=1 ;; esac
  case $ci in ok | n/a) ;; *) ci_fault=1 ;; esac

  if [ "$pin" = none ] || [ "$stamp" != ok ] || [ "$missing" -gt 0 ] || [ "$wiring" != ok ] || [ "$ci_fault" -eq 1 ]; then
    verdict=incomplete
    bad=$((bad + 1))
  elif [ "$behind" != 0 ]; then
    verdict=behind
    behind_n=$((behind_n + 1))
  else
    verdict=ok
    ok=$((ok + 1))
  fi
  [ "$ci_fault" -eq 0 ] || gap_n=$((gap_n + 1))
  if [ "$GAPS" -eq 0 ] || [ "$ci_fault" -eq 1 ]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$repo" "${pin:0:9}" "$behind" "$stamp" "$missing" "$wiring" "$restamp" "$ci" "$verdict" "$own"
  fi
done < <(tail -n +2 "$REGISTRY")

if [ "$OWNS" -eq 1 ]; then
  printf '\nrepo\tpath\treason\n'
  printf '%s' "$OWN_ROWS"
fi

summary="consumers: $ok ok, $behind_n behind, $bad incomplete"
[ "$unread_n" -eq 0 ] || summary="$summary, $unread_n unreadable"
echo "$summary" >&2
if [ "$GAPS" -eq 1 ]; then [ $((gap_n + unread_n)) -eq 0 ]; else [ $((behind_n + bad + unread_n)) -eq 0 ]; fi
