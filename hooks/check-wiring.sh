#!/usr/bin/env bash
# SessionStart check: is the agent-standards submodule actually there, and do the symlinks
# that depend on it resolve?
#
# This file is COPIED into each consuming repo as .claude/check-wiring.sh, never symlinked
# into .claude/agent-standards/hooks/ the way the other hooks are. The failure it detects is
# "the submodule is empty", and a script living inside the submodule does not exist in that
# state, so it could never fire. It has to survive the condition it reports on.
#
# Canonical copy: agent-standards/hooks/check-wiring.sh. The two are byte-identical, so
# updating a project is a plain cp. Change the canonical one first.
#
# The failure mode is silent and expensive: with the submodule uninitialised, CLAUDE.md's
# `@.claude/agent-standards/...` imports resolve to nothing and every symlink under
# .claude/{commands,hooks,skills} dangles. Claude Code reports none of that -- the shared
# working agreement simply is not in context, and the session proceeds as if it never existed.
#
# Submodules are per-worktree. `git submodule update --init` in the main checkout does not
# populate a worktree created later by `git worktree add`, so this fires most often on a
# fresh worktree rather than a fresh clone.
#
# Register in .claude/settings.json:
#   {"hooks":{"SessionStart":[{"hooks":[{"type":"command",
#     "command":"\"$CLAUDE_PROJECT_DIR\"/.claude/check-wiring.sh","timeout":15}]}]}}
#
# stdout from a SessionStart hook is injected into the session as context, so anything printed
# here is what Claude sees. Silent on success. Always exits 0 -- a wiring check must never be
# the reason a session fails to start.
#
# An uninitialised submodule is self-healing: `git submodule update --init --recursive` is
# read-only with respect to everything except .claude/agent-standards/ itself, safe to run
# unconditionally, and idempotent, so this attempts it once before reporting anything. Only a
# failed recovery (offline, no local object cache, dangling symlink pointing past what the
# pinned commit contains) surfaces as a warning.
set -uo pipefail

root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$root" 2>/dev/null || exit 0

[ -f .gitmodules ] && grep -q 'agent-standards' .gitmodules 2>/dev/null || exit 0

if [ ! -f .claude/agent-standards/CLAUDE.md ]; then
    git submodule update --init --recursive -- .claude/agent-standards >/dev/null 2>&1
fi

problems=""

if [ ! -f .claude/agent-standards/CLAUDE.md ]; then
    problems="the submodule is not checked out (.claude/agent-standards/ is empty) -- automatic recovery via 'git submodule update --init --recursive' failed"
else
    broken=""
    for link in .claude/commands/* .claude/hooks/* .claude/skills/*; do
        [ -e "$link" ] && continue          # resolves fine
        [ -L "$link" ] || continue          # a real missing glob, not a dangling link
        broken="$broken ${link}"
    done
    [ -n "$broken" ] && problems="these symlinks dangle:$broken"
fi

[ -z "$problems" ] && exit 0

cat <<EOF
WARNING -- the agent-standards wiring in this repo is broken and could not self-heal: $problems

The shared working agreement (answering style, VCS rules, slash commands, skills) is NOT
loaded in this session, and nothing else will tell you that. Automatic recovery via
'git submodule update --init --recursive' was already attempted and did not fix it -- likely
no network/no local object cache for a missing submodule, or, if the submodule is populated
and a symlink still dangles, the link points at something the pinned commit does not contain
(bump the pin, or repoint a typo'd link at a path that exists under .claude/agent-standards/).

Diagnose and fix by hand, then confirm .claude/agent-standards/CLAUDE.md exists and re-read
this repo's CLAUDE.md.
EOF
exit 0
