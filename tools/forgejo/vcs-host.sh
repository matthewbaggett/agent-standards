#!/usr/bin/env bash
# Shared code for the checked git scripts: vcs-commit.sh, vcs-push.sh, vcs-branch.sh,
# vcs-merge.sh, and vcs-rebase.sh. A script sources this file. Nobody runs it.
#
#   source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/vcs-host.sh"
#
# See docs/Topics/Controlled-Scripts.md for the scripts and docs/Topics/VCS.md for the rules.
#
# The host: the scripts read the address of the `origin` remote. A `github.com` address means
# GitHub. Any other address means Forgejo. There is no setting. The host changes only the text
# the scripts print, such as the web address of a new pull request.
#
# The checks: each script runs its checks in order and stops at the first failure. Each check
# prints one line, `vcs: check <name>: ok`, `skipped`, or the failure. A script prints the full
# result of the git command it wraps, and exits with the exit code of that command.
#
# Exit codes: 0 ok, 1 a check or the git command failed, 64 usage error or a refused flag,
# 65 the message text fails the prose or attribution check.
#
# This file sets no shell options. The script that sources it owns `set -euo pipefail`.

# The sourcing scripts read these.
# shellcheck disable=SC2034
VCS_EX_FAIL=1
VCS_EX_USAGE=64
VCS_EX_LINT=65

# The real folder of this file, with symlinks resolved.
VCS_HOST_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

# The words that mark an AI-attribution line. The same words as hooks/vcs-guard.sh.
VCS_TRAILER_RE='Co-Authored-By:.*(Claude|Anthropic)|noreply@anthropic\.com|Generated with \[?Claude|🤖'

vcs_die() {  # <code> <message>...
  local code="$1"
  shift
  printf 'vcs: %s\n' "$*" >&2
  exit "$code"
}

vcs_note() { printf 'vcs: %s\n' "$*" >&2; }

# vcs_rel <path>: print <path> relative to the repository root when it sits under the root, and
# unchanged when it does not. A fix hint names a command that the reader can copy.
vcs_rel() {
  local top p
  p="$1"
  top="$(vcs_top || true)"
  if [ -n "$top" ]; then
    top="$(cd "$top" && pwd -P)"
    case "$p" in
      /*) p="$(cd "$(dirname "$p")" 2>/dev/null && pwd -P)/$(basename "$p")" ;;
    esac
    case "$p" in "$top"/*) p="${p#"$top"/}" ;; esac
  fi
  printf '%s\n' "$p"
}

# vcs_cd <dir>: a script moves into <dir> when its first two words are `-C <dir>`.
vcs_cd() {  # <dir>
  cd "$1" 2>/dev/null || vcs_die "$VCS_EX_USAGE" "no such directory: $1"
}

vcs_top() { git rev-parse --show-toplevel 2>/dev/null; }

vcs_in_repo() {
  git rev-parse --git-dir >/dev/null 2>&1 || vcs_die "$VCS_EX_FAIL" "this is not a git repository: $PWD"
}

# vcs_origin_url: the address of the origin remote.
vcs_origin_url() {
  git remote get-url origin 2>/dev/null || vcs_die "$VCS_EX_FAIL" "the repository has no origin remote, so the host is unknown"
}

# vcs_host: print `github` or `forgejo`. A github.com address is GitHub. Any other is Forgejo.
vcs_host() {
  local h rest
  rest="$(vcs_remote_parts)" || exit $?
  h="$(printf '%s' "${rest%% *}" | tr '[:upper:]' '[:lower:]')"
  case "$h" in
    github.com | www.github.com) printf 'github\n' ;;
    *) printf 'forgejo\n' ;;
  esac
}

# vcs_remote_parts: print `<host> <owner> <repo>` from the origin address. It reads an https,
# ssh://, git://, or scp-style (git@host:owner/repo.git) address.
vcs_remote_parts() {
  local url h path
  url="$(vcs_origin_url)" || exit $?
  url="${url%.git}"
  url="${url%/}"
  case "$url" in
    *://*)
      url="${url#*://}"
      url="${url#*@}"
      h="${url%%/*}"
      h="${h%%:*}"
      path="${url#*/}" ;;
    *@*:*)
      url="${url#*@}"
      h="${url%%:*}"
      path="${url#*:}" ;;
    *) vcs_die "$VCS_EX_FAIL" "cannot read the origin address: $url" ;;
  esac
  printf '%s %s %s\n' "$h" "${path%%/*}" "${path#*/}"
}

# vcs_default_branch: the default branch of origin. It reads origin/HEAD, then tries main and
# master, then falls back to main.
vcs_default_branch() {
  local ref
  ref="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  if [ -n "$ref" ]; then printf '%s\n' "${ref#origin/}"; return 0; fi
  for ref in main master; do
    if git show-ref --verify --quiet "refs/remotes/origin/$ref" || git show-ref --verify --quiet "refs/heads/$ref"; then
      printf '%s\n' "$ref"
      return 0
    fi
  done
  printf 'main\n'
}

# vcs_compare_url <branch>: the web address that opens a pull request for <branch>.
vcs_compare_url() {
  local host owner repo base parts
  parts="$(vcs_remote_parts)" || exit $?
  read -r host owner repo <<<"$parts"
  base="$(vcs_default_branch)"
  case "$(vcs_host)" in
    github) printf 'https://%s/%s/%s/compare/%s...%s?expand=1\n' "$host" "$owner" "$repo" "$base" "$1" ;;
    *) printf 'https://%s/%s/%s/compare/%s...%s\n' "$host" "$owner" "$repo" "$base" "$1" ;;
  esac
}

# vcs_pr_hint <branch>: one line that says how to open the pull request on this host.
vcs_pr_hint() {
  case "$(vcs_host)" in
    github) printf 'vcs: host=github. Open the pull request: gh pr create --head %s, or open %s\n' "$1" "$(vcs_compare_url "$1")" ;;
    *) printf 'vcs: host=forgejo. Open the pull request: tools/forgejo/vcs-pr.sh create <title> --body-file <file> --draft, or open %s\n' "$(vcs_compare_url "$1")" ;;
  esac
}

# vcs_branch: the current branch, or nothing on a detached head.
vcs_branch() { git symbolic-ref --quiet --short HEAD 2>/dev/null || true; }

# --- the checks -------------------------------------------------------------

vcs_check_ok() { printf 'vcs: check %s: ok\n' "$1"; }
vcs_check_skip() { printf 'vcs: check %s: skipped (%s)\n' "$1" "$2"; }

# vcs_check_flags <word>...: refuse a flag that skips the git hooks.
vcs_check_flags() {
  local a
  for a in "$@"; do
    case "$a" in
      --no-verify) vcs_die "$VCS_EX_USAGE" "--no-verify skips the git hooks, which run the same steps as CI. Drop the flag and run the script again. If a hook fails, read what it reports and fix that. To run one hook alone: git hook run pre-commit. VCS.md § Before you commit." ;;
    esac
  done
}

# vcs_check_not_default <what>: refuse to write on the default branch.
vcs_check_not_default() {
  local b
  b="$(vcs_branch)"
  case "$b" in
    main | master) vcs_die "$VCS_EX_FAIL" "this $1 would land on $b. Work on a <type>/<short-description> branch: vcs-branch.sh create feature/<desc>. VCS.md § Branching." ;;
  esac
  vcs_check_ok "not-default-branch"
}

# vcs_check_branch_name: run the project's scripts/lint-branch-name.sh when it has one.
vcs_check_branch_name() {
  local b top
  b="$(vcs_branch)"
  top="$(vcs_top || true)"
  if [ -z "$b" ]; then vcs_check_skip "branch-name" "detached head"; return 0; fi
  if [ -n "$top" ] && [ -x "$top/scripts/lint-branch-name.sh" ]; then
    local out
    if ! out="$("$top/scripts/lint-branch-name.sh" "$b" 2>&1)"; then
      printf '%s\n' "$out" >&2
      vcs_die "$VCS_EX_FAIL" "check branch-name failed for '$b'. Rename it: vcs-branch.sh rename <type>/<short-description>. The script checks the new name, then renames."
    fi
    vcs_check_ok "branch-name"
  else
    vcs_check_skip "branch-name" "no scripts/lint-branch-name.sh"
  fi
}

# vcs_find_linter: print the path of tools/vale/lint-prose.sh, or nothing.
vcs_find_linter() {
  local d top
  top="$(vcs_top || true)"
  # The script's own checkout first, then the project's submodule, then the project itself.
  for d in "$VCS_HOST_DIR/../.." "$top/.claude/agent-standards" "$top"; do
    if [ -x "$d/tools/vale/lint-prose.sh" ]; then printf '%s\n' "$d/tools/vale/lint-prose.sh"; return 0; fi
  done
  return 0
}

# vcs_check_text <file> <what>: the attribution check, then the prose lint, on one text.
vcs_check_text() {
  local file="$1" what="$2" lint top out rc=0
  if grep -Eiq -- "$VCS_TRAILER_RE" "$file"; then
    vcs_die "$VCS_EX_LINT" "the $what carries an AI-attribution line (Co-Authored-By: Claude, Generated with Claude Code, or similar). The user's rules forbid it, and they beat the platform default that asks for one. Delete that line from the $what, then run the script again."
  fi
  vcs_check_ok "attribution"
  top="$(vcs_top || true)"
  lint="$(vcs_find_linter)"
  if [ -z "$lint" ] || [ -z "$top" ] || [ ! -f "$top/.vale.ini" ] || ! command -v vale >/dev/null 2>&1; then
    vcs_check_skip "prose" "no linter, no .vale.ini, or no vale"
    return 0
  fi
  out="$(cd "$top" && "$lint" "$file" 2>&1)" || rc=$?
  case "$rc" in
    0) vcs_check_ok "prose" ;;
    1)
      printf '%s\n' "$out" >&2
      vcs_note "To check new wording before you run the script again: $(vcs_rel "$lint") \"<the new $what>\""
      vcs_die "$VCS_EX_LINT" "the $what breaks the prose lint. Rewrite it with the fixes above, check it with the command above, then run the script again."
      ;;
    *) vcs_check_skip "prose" "the linter could not run (exit $rc)" ;;
  esac
}

# vcs_message_file <word>...: copy the message text of a git command line to a new .md file and
# print its path. It reads -m, --message, -F, and --file in each spelling. A file with no text
# is empty.
vcs_message_file() {
  local out a next="" f
  out="$(mktemp "${TMPDIR:-/tmp}/vcs-msg.XXXXXX")" && mv "$out" "$out.md" && out="$out.md"
  for a in "$@"; do
    if [ -n "$next" ]; then
      case "$next" in
        m) printf '%s\n\n' "$a" >>"$out" ;;
        f) if [ "$a" = "-" ]; then :; elif [ -f "$a" ]; then { cat "$a"; printf '\n\n'; } >>"$out"; fi ;;
      esac
      next=""
      continue
    fi
    case "$a" in
      --message=*) printf '%s\n\n' "${a#--message=}" >>"$out" ;;
      --file=*) f="${a#--file=}"; if [ -f "$f" ]; then { cat "$f"; printf '\n\n'; } >>"$out"; fi ;;
      --message) next=m ;;
      --file) next=f ;;
      --*) ;;
      -m | -?*m) next=m ;;
      -F | -?*F) next=f ;;
      -m?*) printf '%s\n\n' "${a#-m}" >>"$out" ;;
      -F?*) f="${a#-F}"; if [ -f "$f" ]; then { cat "$f"; printf '\n\n'; } >>"$out"; fi ;;
    esac
  done
  printf '%s\n' "$out"
}

# vcs_wiring_run: run check-wiring.sh --ci when the project has one. It sets VCS_WIRING_OUT to
# the output and VCS_WIRING_TOP to the project folder. It returns 0 when the wiring holds, 1 when
# it fails, and 2 when the check is off or the project has none. Set
# AGENT_STANDARDS_WIRING_GUARD=off to skip it on purpose, as the guard hook allows.
vcs_wiring_run() {
  local top w
  VCS_WIRING_OUT=""
  VCS_WIRING_TOP=""
  VCS_WIRING_CHECK=""
  if [ "${AGENT_STANDARDS_WIRING_GUARD:-on}" = off ]; then VCS_WIRING_OUT="AGENT_STANDARDS_WIRING_GUARD=off"; return 2; fi
  top="$(vcs_top || true)"
  w=""
  if [ -n "$top" ]; then
    if [ -f "$top/.claude/agent-standards/hooks/check-wiring.sh" ]; then
      w="$top/.claude/agent-standards/hooks/check-wiring.sh"
    elif [ ! -e "$top/.claude/agent-standards" ] && [ -f "$top/bin/install.sh" ] && [ -f "$top/hooks/check-wiring.sh" ]; then
      w="$top/hooks/check-wiring.sh"
    fi
  fi
  if [ -z "$w" ]; then VCS_WIRING_OUT="no check-wiring.sh"; return 2; fi
  VCS_WIRING_TOP="$top"
  VCS_WIRING_CHECK="$w"
  if ! VCS_WIRING_OUT="$(cd "$top" && CLAUDE_PROJECT_DIR="$top" bash "$w" --ci 2>&1)"; then return 1; fi
  return 0
}

# vcs_check_wiring: run vcs_wiring_run, and stop the script when the wiring fails.
vcs_check_wiring() {
  local rc=0
  vcs_wiring_run || rc=$?
  case "$rc" in
    2) vcs_check_skip "wiring" "$VCS_WIRING_OUT" ;;
    1)
      printf '%s\n' "$VCS_WIRING_OUT" >&2
      vcs_note "To repair the wiring, run from $VCS_WIRING_TOP: $(vcs_rel "${VCS_WIRING_CHECK%/hooks/check-wiring.sh}/bin/install.sh")"
      vcs_note "Read what the installer changed, then commit .claude/ with any submodule bump. To run only this check: $(vcs_rel "$VCS_WIRING_CHECK") --ci"
      vcs_die "$VCS_EX_FAIL" "check wiring failed in $VCS_WIRING_TOP. Fix each line above, or run the installer, then run the script again. README.md § Session-start wiring check."
      ;;
    *) vcs_check_ok "wiring" ;;
  esac
}

# vcs_check_project <phase>: run the project's own checks. The project names them in an
# executable scripts/vcs-checks.sh. It gets the phase (commit, push, merge, or rebase) as its
# one argument. A non-zero exit stops the script. This is where a project names ShellCheck,
# a prose lint of staged files, or any other check.
vcs_check_project() {
  local top
  top="$(vcs_top || true)"
  if [ -n "$top" ] && [ -x "$top/scripts/vcs-checks.sh" ]; then
    if ! (cd "$top" && ./scripts/vcs-checks.sh "$1"); then
      vcs_note "To run only this check, from $top: ./scripts/vcs-checks.sh $1"
      vcs_die "$VCS_EX_FAIL" "check project ($1) failed. Fix what the lines above report, run the check alone until it passes, then run the script again."
    fi
    vcs_check_ok "project"
  else
    vcs_check_skip "project" "no scripts/vcs-checks.sh"
  fi
}

# vcs_run <git word>...: run git, print its full output, and exit with its exit code.
vcs_run() {
  local rc=0
  git "$@" || rc=$?
  if [ "$rc" -ne 0 ]; then
    vcs_note "git $1 failed with exit $rc. Read the output above before the next step."
  fi
  return "$rc"
}
