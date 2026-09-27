#!/usr/bin/env bash
# PreToolUse hook for TodoWrite. Enforces docs/Topics/TaskList.md.
# Wired up via hooks/tasklist-hooks.settings.json (see bin/install-tasklist-hook.sh).
# Reads the PreToolUse event JSON on stdin. Exit 2 plus stderr blocks the call
# and feeds the message back to Claude. Exit 0 allows it.
set -euo pipefail

python3 -c "$(cat <<'PY'
import json
import sys

try:
    event = json.load(sys.stdin)
except json.JSONDecodeError as exc:
    print(f"validate-tasklist: could not parse hook input as JSON: {exc}", file=sys.stderr)
    sys.exit(2)

todos = event.get("tool_input", {}).get("todos")
if not isinstance(todos, list):
    print("validate-tasklist: TodoWrite call has no `todos` array", file=sys.stderr)
    sys.exit(2)

valid_statuses = {"pending", "in_progress", "completed"}
in_progress = 0
problems = []

for i, item in enumerate(todos):
    if not isinstance(item, dict):
        problems.append(f"item {i}: not an object")
        continue
    content = item.get("content")
    if not isinstance(content, str) or not content.strip():
        problems.append(f"item {i}: missing or empty `content`")
    status = item.get("status")
    if status not in valid_statuses:
        problems.append(f"item {i}: invalid `status` {status!r} (expected one of {sorted(valid_statuses)})")
    elif status == "in_progress":
        in_progress += 1

if in_progress > 1:
    problems.append(f"{in_progress} items are `in_progress`. Keep exactly one at a time")

if problems:
    print("validate-tasklist: task list violates docs/Topics/TaskList.md:", file=sys.stderr)
    for p in problems:
        print(f"  - {p}", file=sys.stderr)
    sys.exit(2)

sys.exit(0)
PY
)"
