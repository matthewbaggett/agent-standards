#!/usr/bin/env bash
# SessionStart check: does a .claude/settings.local.json in this repo hold a credential?
#
# Canonical copy: agent-standards/hooks/check-local-credentials.sh. Symlink it into a consuming
# project's .claude/hooks/, and register it as a SessionStart hook. See README.md § Session-start
# credential check, and templates/vcs-guard.settings.json.
#
# How a secret gets there: you approve a command that holds a literal secret, with the "for all
# later sessions" option. Claude Code then saves the whole command, secret included, in permissions.allow of
# .claude/settings.local.json. A worktree script that copies that file then spreads the secret to
# every new worktree. One scrub found 12 such files. VCS.md § Ground rules has the rule that
# prevents it.
#
# It reads the settings.local.json of every worktree of this repo (git worktree list), so a copy
# in a sibling worktree shows up too. It prints the file names only. It never prints a value,
# because stdout from a SessionStart hook goes into the session as context.
#
# Silent when nothing matches. Always exits 0: a check must never be the reason a session fails
# to start.
#
# Register in .claude/settings.json:
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/check-local-credentials.sh","timeout":15}]}]}}
set -uo pipefail

# The same patterns as the scrub that removed the first set of hits.
PATTERN='AWS_SECRET_ACCESS_KEY|AWS_ACCESS_KEY_ID|PVEAPIToken=|pveum user token (add|remove)'

root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$root" 2>/dev/null || exit 0
# git worktree list prints resolved paths. Resolve this one too, so a symlinked path such as
# macOS /var -> /private/var doesn't list the same file twice.
root=$(pwd -P)

{
    printf '%s\n' "$root"
    git worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p'
} | sort -u | {
    hits=""
    while IFS= read -r dir; do
        f="$dir/.claude/settings.local.json"
        [ -f "$f" ] || continue
        grep -Eq -- "$PATTERN" "$f" 2>/dev/null && hits="$hits
  - $f"
    done

    [ -n "$hits" ] || exit 0

    cat <<EOF
WARNING: these .claude/settings.local.json files hold what looks like a credential
(AWS_SECRET_ACCESS_KEY, AWS_ACCESS_KEY_ID, PVEAPIToken=, or a pveum token command):$hits

A permissions.allow entry saved the secret when someone approved a command with a literal
secret in it. Tell the user. Don't print, copy, or quote the value. The user removes each entry
and rotates the credential. From now on, pass a secret through an environment variable
from 'op read' or a file, so permissions.allow never stores it. VCS.md § Ground rules.
EOF
}
exit 0
