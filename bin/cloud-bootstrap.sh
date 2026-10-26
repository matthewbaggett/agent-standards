#!/usr/bin/env bash
# Prepare a Claude cloud session to work on git.grey.ooo repos. Run it once, at the top of the
# session, before any skill of this repo.
#
# Why: a cloud session clones a Forgejo repo in the middle of the session. So the session start
# loads none of the repo's skills, hooks, or tools. The container also has no `ssh`, no `vale`,
# and no running Docker daemon. The proxy of the session adds robot's token to each HTTPS call to
# git.grey.ooo, so this script needs no secret, and it never prints one.
#
# What it does, in order. Each step is idempotent, so a second run is safe:
#   1. Git: rewrite ssh://git@git.grey.ooo:222/ to HTTPS, and commit as robot with no signing.
#   2. Clone each repo under $CLOUD_WORKDIR with its submodules, or fast-forward its main.
#   3. Install vale and shellcheck into ~/.local/bin, and run `vale sync` in each clone.
#   4. Start dockerd when it isn't running.
#   5. Link the skills and commands of each clone into ~/.claude, so the Skill tool lists them.
#      A consuming project gives its .claude/skills. agent-standards gives skills/.
#      An existing entry of the same name stays. The first repo wins.
#  5b. Link the Forgejo script pack and the ward scripts into ~/.local/bin.
#   6. Print a summary line for each step, and the export line for each later Bash call. A
#      script outside a clone reads the host from FORGEJO_HOST.
#
# Usage: cloud-bootstrap.sh [owner/name]...   default: Grey.ooo/agent-standards
# env:   CLOUD_WORKDIR   where the clones go. Default: /home/user.
#        FORGEJO_HOST    default: git.grey.ooo.
# Exit 0 = ready. 1 = a step failed (the summary names it). 2 = not a cloud session.
set -uo pipefail

host="${FORGEJO_HOST:-git.grey.ooo}"
workdir="${CLOUD_WORKDIR:-/home/user}"
bindir="$HOME/.local/bin"
vale_version="3.21.0" # the CI pin, in .github/workflows/ci.yml
shellcheck_version="0.10.0"
failed=0

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || {
  echo "cloud-bootstrap: CLAUDE_CODE_REMOTE isn't true. This script is for a cloud session only." >&2
  exit 2
}
[ $# -gt 0 ] || set -- Grey.ooo/agent-standards

say() { printf 'cloud-bootstrap: %s\n' "$*"; }
fail() { say "FAIL $*"; failed=1; }

# 1. Git.
git config --global "url.https://$host/.insteadOf" "ssh://git@$host:222/"
git config --global user.name robot
git config --global user.email "robot@grey.ooo"
git config --global commit.gpgsign false
say "git: ssh rewrite on, identity robot <robot@grey.ooo>, signing off"

# 2. Clones.
clones=()
for repo in "$@"; do
  dir="$workdir/${repo##*/}"
  if [ -d "$dir/.git" ]; then
    if git -C "$dir" pull --ff-only --quiet origin main 2>/dev/null \
      && git -C "$dir" submodule update --init --recursive --quiet; then
      say "clone: $repo updated in $dir"
    else
      fail "clone: $repo in $dir didn't fast-forward. Check it by hand"
    fi
  elif git clone --quiet --recurse-submodules "https://$host/$repo.git" "$dir"; then
    say "clone: $repo cloned to $dir"
  else
    fail "clone: $repo didn't clone"
    continue
  fi
  clones+=("$dir")
done

# 3. Tools.
mkdir -p "$bindir"
case ":$PATH:" in *":$bindir:"*) ;; *) export PATH="$bindir:$PATH" ;; esac
fetch_tool() { # <name> <url> <path in archive>
  local name="$1" url="$2" member="$3" tmp
  command -v "$name" >/dev/null 2>&1 && return 0
  tmp="$(mktemp -d)"
  if curl -fsSL "$url" -o "$tmp/a" && tar -xf "$tmp/a" -C "$tmp" "$member"; then
    install -m 0755 "$tmp/$member" "$bindir/$name"
  fi
  rm -rf "$tmp"
  command -v "$name" >/dev/null 2>&1
}
fetch_tool vale "https://github.com/errata-ai/vale/releases/download/v$vale_version/vale_${vale_version}_Linux_64-bit.tar.gz" vale \
  || fail "tools: vale didn't install"
fetch_tool shellcheck "https://github.com/koalaman/shellcheck/releases/download/v$shellcheck_version/shellcheck-v$shellcheck_version.linux.x86_64.tar.xz" "shellcheck-v$shellcheck_version/shellcheck" \
  || fail "tools: shellcheck didn't install"
for dir in "${clones[@]}"; do
  if [ -f "$dir/.vale.ini" ]; then (cd "$dir" && vale sync >/dev/null 2>&1) || true; fi
done
say "tools: vale $(vale --version 2>/dev/null | awk '{print $NF}'), shellcheck $(shellcheck --version 2>/dev/null | awk '/^version/{print $2}')"

# 4. Docker.
if docker info >/dev/null 2>&1; then
  say "docker: running"
elif command -v dockerd >/dev/null 2>&1; then
  (dockerd >/tmp/dockerd.log 2>&1 &)
  for _ in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
  if docker info >/dev/null 2>&1; then say "docker: started"; else fail "docker: dockerd didn't start. See /tmp/dockerd.log"; fi
else
  say "docker: not installed. A bed that needs a stack can't open"
fi

# 5. Skills and commands.
linked=0
mkdir -p "$HOME/.claude/skills" "$HOME/.claude/commands"
for dir in "${clones[@]}"; do
  for src in "$dir/.claude/skills" "$dir/skills"; do
    [ -d "$src" ] || continue
    for s in "$src"/*/; do
      [ -f "$s/SKILL.md" ] || continue
      dest="$HOME/.claude/skills/$(basename "$s")"
      [ -e "$dest" ] || { ln -s "$(readlink -f "$s")" "$dest"; linked=$((linked + 1)); }
    done
  done
  for src in "$dir/.claude/commands" "$dir/commands"; do
    [ -d "$src" ] || continue
    for c in "$src"/*.md; do
      [ -f "$c" ] || continue
      dest="$HOME/.claude/commands/$(basename "$c")"
      [ -e "$dest" ] || { ln -s "$(readlink -f "$c")" "$dest"; linked=$((linked + 1)); }
    done
  done
done
say "skills: linked $linked new skills and commands into ~/.claude"

# 5b. The Forgejo script pack and the ward scripts, so a skill can call them by bare name.
linked=0
for dir in "${clones[@]}"; do
  for f in "$dir"/tools/forgejo/forgejo-*.sh "$dir"/tools/forgejo/watch-pr.sh \
    "$dir"/bin/forgejo-*.sh "$dir"/bin/watch-pr.sh "$dir"/bin/ward-table.sh \
    "$dir"/bin/find-triage-loop.sh "$dir"/bin/lint-prose.sh "$dir"/bin/cloud-round-lock.sh; do
    [ -f "$f" ] || continue
    case "$f" in *.test.sh | */forgejo-lib.sh | */forgejo-test-lib.sh) continue ;; esac
    dest="$bindir/$(basename "$f")"
    [ -e "$dest" ] || { ln -s "$(readlink -f "$f")" "$dest"; linked=$((linked + 1)); }
  done
done
say "scripts: linked $linked new scripts into $bindir"

# 6. Summary.
say "run this at the top of each later Bash call: export PATH=\"$bindir:\$PATH\" FORGEJO_HOST=$host"
if [ "$failed" -eq 0 ]; then say "ready"; else say "not ready. Fix each FAIL line above"; fi
exit "$failed"
