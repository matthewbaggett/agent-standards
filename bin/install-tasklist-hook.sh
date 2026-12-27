#!/usr/bin/env bash
# Symlinks hooks/remind-tasklist.sh into .claude/hooks/, and merges
# hooks/tasklist-hooks.settings.json into a consuming project's own
# .claude/settings.json. See docs/Topics/TaskList.md.
#
# It also removes what an earlier run added for the retired validate-tasklist.sh: the link and
# the settings entry. Any other hook in the same entry stays.
#
# settings.json has no include or extends mechanism, so this is the
# distribution step. Run it once after `git submodule add`, and again after
# any update to hooks/tasklist-hooks.settings.json.
#
# Usage: .claude/agent-standards/bin/install-tasklist-hook.sh [target-repo-root]
# Safe to run again. It does not duplicate the symlink, and it does not
# clobber keys the target settings.json already owns.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAGMENT="$SCRIPT_DIR/../hooks/tasklist-hooks.settings.json"
TARGET_ROOT="${1:-.}"
TARGET="$TARGET_ROOT/.claude/settings.json"
HOOK_DIR="$TARGET_ROOT/.claude/hooks"

if [[ ! -f "$FRAGMENT" ]]; then
  echo "install-tasklist-hook: fragment not found at $FRAGMENT" >&2
  exit 1
fi

mkdir -p "$(dirname "$TARGET")" "$HOOK_DIR"
[[ -f "$TARGET" ]] || echo '{}' > "$TARGET"
hook=remind-tasklist.sh
[[ -e "$HOOK_DIR/$hook" || -L "$HOOK_DIR/$hook" ]] || ln -s "../agent-standards/hooks/$hook" "$HOOK_DIR/$hook"
# Only a link goes. A real file of that name belongs to the project.
[[ ! -L "$HOOK_DIR/validate-tasklist.sh" ]] || rm "$HOOK_DIR/validate-tasklist.sh"
# A project's own file keeps its settings entry too.
keep_validate=0
[[ ! -e "$HOOK_DIR/validate-tasklist.sh" ]] || keep_validate=1

python3 -c "$(cat <<'PY'
import json
import sys

fragment_path, target_path = sys.argv[1], sys.argv[2]

with open(fragment_path) as f:
    fragment = json.load(f)
with open(target_path) as f:
    target = json.load(f)

target.setdefault("env", {}).update(fragment.get("env", {}))

pre = target.get("hooks", {}).get("PreToolUse")
if sys.argv[3] == "0" and pre is not None:
    kept = []
    for block in pre:
        hooks = block.get("hooks", [])
        rest = [h for h in hooks if not h.get("command", "").endswith("/.claude/hooks/validate-tasklist.sh")]
        if len(rest) == len(hooks):
            kept.append(block)
        elif rest:
            kept.append({**block, "hooks": rest})
    if kept:
        target["hooks"]["PreToolUse"] = kept
    else:
        del target["hooks"]["PreToolUse"]

for event, matchers in fragment.get("hooks", {}).items():
    existing = target.setdefault("hooks", {}).setdefault(event, [])
    for matcher_block in matchers:
        already_present = any(
            e.get("matcher") == matcher_block.get("matcher") and e.get("hooks") == matcher_block.get("hooks")
            for e in existing
        )
        if not already_present:
            existing.append(matcher_block)

with open(target_path, "w") as f:
    json.dump(target, f, indent=2)
    f.write("\n")

print(f"install-tasklist-hook: merged into {target_path}")
PY
)" "$FRAGMENT" "$TARGET" "$keep_validate"
