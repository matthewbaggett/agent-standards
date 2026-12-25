#!/usr/bin/env bash
# SessionStart hook: tell the session about the `vcs` binary, and what to do when it is missing.
#
# Every project that imports agent-standards gets `vcs` through mise, and the hk hooks run the
# checks that a bare `vcs git commit` doesn't. A session that doesn't know this reaches for bare
# `git`, `gh`, or `tea`. The vcs-guard hook then refuses the call, late and with no context. This
# hook gives the rule at the start of the session.
#
# Stdout of a SessionStart hook is injected as context. The hook prints:
#   - `vcs` found: a short primer, with the version, and when to use which verb. Then a self-test
#     of five local checks, each `[ok]` or `[FIX]` with the step to take: the binary runs, its
#     version matches the mise.toml pin, it has the `vale` verb that hk.pkl runs, hk.pkl and the
#     git hooks are installed, and a forge sign-in exists. The self-test makes no network call.
#   - `vcs` missing: the steps that get it into the project's mise.toml and hk.pkl, and a ban on a
#     fallback to bare git or gh.
#
# It acts on every source (startup, resume, clear, compact), because a primer that a compaction
# dropped must come back. It prints nothing for a directory that is not a git repository.
# VCS_AWARENESS=off turns it off. It always exits 0: a hook must never be the reason a session
# fails to start.
#
# Canonical copy: agent-standards/hooks/vcs-awareness.sh. Symlink it into .claude/hooks/.
# Register in .claude/settings.json (templates/vcs-awareness.settings.json does this):
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/vcs-awareness.sh","timeout":10}]}]}}
#
# Test table: hooks/vcs-awareness.test.sh.
set -uo pipefail

[ "${VCS_AWARENESS:-on}" = off ] && exit 0
[ -t 0 ] || cat >/dev/null 2>&1 || true

project="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$project" 2>/dev/null || exit 0
git rev-parse --git-dir >/dev/null 2>&1 || exit 0

version=""
if command -v vcs >/dev/null 2>&1; then
    version=$(vcs --version 2>/dev/null | head -n1)
    [ -n "$version" ] || version="(version unknown)"
fi

# selftest: check that the installed `vcs` works and that the project wires it in. It prints one
# line for each check: `[ok]` or `[FIX]` with the step to take. It reads only local state and runs
# no network call, so it is fast and works offline.
selftest() {
    local ok=0 fix=0 out="" pin="" want="" have="" floor="" src="" hp="" hookfile=""
    pass() { ok=$((ok + 1)); out+="  [ok]  $1"$'\n'; }
    need() { fix=$((fix + 1)); out+="  [FIX] $1"$'\n'; }

    # 1. The binary runs, and a verb of the git noun answers.
    src=$(command -v vcs)
    if vcs git branch list >/dev/null 2>&1; then
        pass "vcs runs ($src)"
    else
        need "vcs fails on \`vcs git branch list\` ($src). Run \`mise install\`, then \`mise exec -- vcs git branch list\`. Report the output if it still fails."
    fi

    # 2. The version matches the pin in mise.toml.
    pin=$(grep -h 'matthewbaggett/vcs' mise.toml .mise.toml 2>/dev/null | head -n1)
    if [ -z "$pin" ]; then
        need "mise.toml has no \`vcs\` pin. Merge .claude/agent-standards/templates/mise.toml into it, on a branch, then run \`mise install\`."
    else
        # A pin has two forms: `= { version = "1.2.3", ... }` and `= "1.2.3"`.
        want=$(printf '%s' "$pin" | sed -n 's/.*version *= *"\([^"]*\)".*/\1/p')
        [ -n "$want" ] || want=$(printf '%s' "$pin" | sed -n 's/.*vcs"\{0,1\} *= *"\([0-9][^"]*\)".*/\1/p')
        have=$(printf '%s' "$version" | sed -n 's/^[^0-9]*\([0-9][0-9.]*\).*/\1/p')
        # The floor is the pin of agent-standards itself. The skills use the verbs of that
        # release, so an older project pin hides verbs from each session in the project.
        floor=$(grep -h 'matthewbaggett/vcs' "${VCS_STANDARDS_MISE:-$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")")/../mise.toml}" 2>/dev/null |
            head -n1 | sed -n 's/.*version *= *"\([^"]*\)".*/\1/p')
        if [ -n "$want" ] && [ -n "$floor" ] && [ "$want" != "$floor" ] &&
            [ "$(printf '%s\n%s\n' "$want" "$floor" | sort -t. -k1,1n -k2,2n -k3,3n | head -n1)" = "$want" ]; then
            need "mise.toml pins vcs $want, and the skills expect $floor or newer. A verb such as \`vcs ci dispatch\` can be missing. Move the pin on a branch, then run \`mise install\`. Meanwhile, run \`vcs help <noun>\` from \$HOME before you say that \`vcs\` cannot do a step."
        fi
        if [ -z "$want" ] || [ -z "$have" ]; then
            pass "vcs version $version (no exact pin to compare)"
        elif [ "$want" = "$have" ]; then
            pass "vcs $have matches the mise.toml pin"
        else
            need "vcs $have is installed, but mise.toml pins $want. Run \`mise install\`. If \`command -v vcs\` ($src) still shows the old binary, a copy outside mise comes first on PATH. Tell the user to remove it or move mise's shims first. Use \`mise exec -- vcs\` meanwhile."
        fi
    fi

    # 3. The verb that the hk vcs-vale step needs.
    if [ -f hk.pkl ] && grep -q 'vcs vale' hk.pkl 2>/dev/null; then
        if vcs vale --version >/dev/null 2>&1; then
            pass "vcs has the vale verb that hk.pkl needs"
        else
            need "hk.pkl runs \`vcs vale\`, but this vcs has no such verb. The pre-commit hook would fail. Install the pinned vcs with \`mise install\`."
        fi
    fi

    # 4. The project's hk config, and the git hooks that run it.
    if [ ! -f hk.pkl ]; then
        need "no hk.pkl. Copy .claude/agent-standards/templates/hk.pkl to the project root, on a branch."
    else
        if ! grep -q 'vcs-installed' hk.pkl 2>/dev/null; then
            need "hk.pkl has no \`vcs-installed\` step. Add it from .claude/agent-standards/templates/hk.pkl."
        fi
        if ! command -v hk >/dev/null 2>&1; then
            need "hk is not on PATH. Run \`mise install\`."
        else
            hp=$(git config --get core.hooksPath 2>/dev/null || true)
            hookfile=$(git rev-parse --git-path hooks/pre-commit 2>/dev/null || true)
            if [ -n "$hp" ]; then
                need "core.hooksPath is '$hp', so the hk hooks never run. Ask the user to unset it, then run \`mise run hooks\`."
            elif [ -n "$hookfile" ] && [ -x "$hookfile" ]; then
                pass "the git pre-commit hook is installed"
            else
                need "the git hooks are not installed. Ask the user, then run \`mise run hooks\`. A session never installs a git hook by itself."
            fi
        fi
    fi

    # 5. Forge sign-in. It reads local config only, never a secret value.
    if [ -n "${VCS_TOKEN:-}" ]; then
        pass "VCS_TOKEN is set"
    elif command -v tea >/dev/null 2>&1 && tea logins list 2>/dev/null | grep -q 'https\?://'; then
        pass "a tea login exists, and vcs reads it"
    else
        need "no forge sign-in. The user must set VCS_TOKEN or run \`tea login add\`. Never ask the user to paste a token into chat."
    fi

    printf 'VCS SELF-TEST: %s ok, %s to fix.\n%s' "$ok" "$fix" "$out"
    if [ "$fix" -gt 0 ]; then
        printf 'Do each [FIX] step you may run yourself (mise install is safe). Ask the user for the rest. Say in your first reply what failed and what you did. If vcs itself fails, do read-only git only.\n'
    fi
}

if [ -n "$version" ]; then
    cat <<EOF
VCS: the \`vcs\` binary is installed: $version. Run it directly as \`vcs <noun> <verb> [args]\`.

  | Job | Command |
  |---|---|
  | Commit, push, branch, merge, rebase | \`vcs git commit\`, \`push\`, \`branch\`, \`merge\`, \`rebase\` |
  | Open, edit, ready, close, merge a PR | \`vcs pr create\`, \`edit\`, \`ready\`, \`close\`, \`merge\` |
  | Read a PR, list PRs, watch CI | \`vcs pr status\`, \`list\`, \`watch <index>\` |
  | Issue or PR comment | \`vcs comment add\` |
  | Issues | \`vcs issue create\`, \`list\`, \`view\`, \`edit\` |
  | CI runs and red jobs | \`vcs ci runs\`, \`jobs\`, \`log\`, \`failed\` |

Rules:
- Never run a bare \`git commit\`, \`push\`, \`merge\`, \`rebase\`, or a \`git branch\` write. The guard hook
  refuses them. Use \`vcs git <verb>\`. \`git status\`, \`log\`, \`diff\`, \`show\`, and \`fetch\` stay open.
- Never use \`gh\`. Never write to an issue or a PR with \`tea\`, \`fj\`, or \`curl\`. Use \`vcs\`.
- Run \`vcs git commit\` as its own Bash call. Read its whole result before the next step.
- A command that exits 65 found a prose or branch-name fault in its text. Fix the text.
- A wrong call prints a \`usage:\` line. Run \`vcs\` alone for the noun list. Don't guess a bare git form.

EOF
    selftest
    exit 0
fi

# vcs is not on PATH. Find out why, so the note names the right step.
pin="no"
[ -f mise.toml ] && grep -q 'matthewbaggett/vcs' mise.toml 2>/dev/null && pin="yes"
[ -f .mise.toml ] && grep -q 'matthewbaggett/vcs' .mise.toml 2>/dev/null && pin="yes"
have_mise="no"
command -v mise >/dev/null 2>&1 && have_mise="yes"
via_mise=""
if [ "$have_mise" = yes ] && [ "$pin" = yes ]; then
    via_mise=$(mise which vcs 2>/dev/null || true)
fi

cat <<EOF
VCS: the \`vcs\` binary is NOT on PATH. Every agent-standards project must have it, through mise
and hk. Do not fall back to a bare \`git commit\`, \`git push\`, \`gh\`, \`tea\`, or \`curl\` to Forgejo. The
guard hook refuses them. Get \`vcs\` first.

EOF

if [ -n "$via_mise" ]; then
    cat <<EOF
Cause: mise has \`vcs\` ($via_mise) but this shell does not activate mise.
  1. Run \`mise exec -- vcs --version\` to confirm.
  2. Run each command as \`mise exec -- vcs <noun> <verb>\` for this session.
  3. Tell the user to add \`eval "\$(mise activate <shell>)"\` to the shell profile.
EOF
elif [ "$pin" = yes ] && [ "$have_mise" = yes ]; then
    cat <<EOF
Cause: the project's mise.toml pins \`vcs\`, but the tool is not installed.
  1. Run \`mise install\`. It is safe and local.
  2. Run \`vcs --version\` to confirm. If it still fails, run \`mise doctor\` and report the output.
  3. Run \`mise run hooks\` only when the user agrees. It installs the hk git hooks.
EOF
elif [ "$have_mise" = yes ]; then
    cat <<EOF
Cause: the project's mise.toml does not pin \`vcs\`. Put it there. This is a project change, so
make it on a branch, in a pull request of its own, unless the user says otherwise.
  1. Merge \`.claude/agent-standards/templates/mise.toml\` into the project's mise.toml. It holds the
     pinned \`"github:matthewbaggett/vcs"\` line with \`rename_exe = "vcs"\`.
  2. Copy \`.claude/agent-standards/templates/hk.pkl\` to the project root if the project has none.
     Add its \`vcs-installed\` step to an hk.pkl that exists.
  3. Run \`mise install\`, then \`vcs --version\`.
  4. Ask the user before \`mise run hooks\`. A session never installs a git hook by itself.
EOF
else
    cat <<EOF
Cause: mise is not installed on this machine.
  1. Tell the user. Install mise from <https://mise.jdx.dev>, which needs the user's approval.
  2. Then follow \`.claude/agent-standards/docs/Topics/Vcs-Binary.md\`: pin \`vcs\` in mise.toml, run
     \`mise install\`, copy hk.pkl, run \`mise run hooks\`.
EOF
fi

cat <<EOF

Until \`vcs\` works, do read-only work only: \`git status\`, \`log\`, \`diff\`, \`show\`, \`fetch\`. Say in
your first reply that \`vcs\` is missing, and what you did about it. See
\`.claude/agent-standards/docs/Topics/Vcs-Binary.md\`.
EOF
exit 0
