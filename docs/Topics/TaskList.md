# Task list conventions

How Claude uses the built-in task-tracking tool for multi-step work in this project.
`CLAUDE.md`'s ["Showing progress"](../../CLAUDE.md#showing-progress--a-task-list-not-a-prose-plan)
section sets the practice: keep a live list, and move each row through pending, in progress,
and complete. This file covers the mechanics: which tool runs, how to turn it on, and how to
check it automatically, through `.claude/settings.json`.

## Background: How the two tools differ

Claude Code ships two generations of task tracking. Which one runs, if either, depends on the
model and on two environment variables.

| Tool | Shape | Runs when |
|---|---|---|
| `TodoWrite` | One call replaces the whole list. Each item has `content`, `activeForm`, and `status` | `CLAUDE_CODE_ENABLE_TASKS=0`, with task tools on |
| `TaskCreate`, `TaskGet`, `TaskList`, `TaskUpdate` | Split across calls. `TaskUpdate` changes one task's status per call | The default set on a model with task tools, unless `CLAUDE_CODE_ENABLE_TASKS=0` |
| Neither | Claude tracks multi-step work without a written list | The default on every other model |

Task tools run by default on a fixed set of models:

- Claude 3.x
- Opus 4 through 4.7
- Sonnet 4 through 4.6
- Haiku 4.5

A newer model, such as Sonnet 5, has no task-tracking tool by default. A project must turn one
on.

## Turn on the tool set

Put these two keys in `.claude/settings.json`'s `env` block. Claude Code applies `env` to the
session itself, not only to hooks and other subprocesses. Add the same two keys to
`~/.claude/settings.json` so every project gets the tools:

```json
{
  "env": {
    "CLAUDE_CODE_ENABLE_TODO_TOOLS": "1",
    "CLAUDE_CODE_ENABLE_TASKS": "1"
  }
}
```

- `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` turns task tracking on for every model, including one where
  it's off by default. Without it, a session on a newer model, such as Sonnet 5, has no task
  tool. This is why the tools exist in some sessions and not in others.
- `CLAUDE_CODE_ENABLE_TASKS=1` selects the four-tool set (`TaskCreate`, `TaskGet`, `TaskList`,
  `TaskUpdate`).

**Don't set `CLAUDE_CODE_ENABLE_TASKS=0`.** A project `env` value beats the user-level value. A
pin to `0` takes the four-tool set away from that project. It's no longer in the fragment. If a
project's `.claude/settings.json` still carries the pin, run the install script below to
replace it. A `.claude/settings.local.json` entry also overrides it for one machine.

The hook below only fires on a `TodoWrite` call. With the four-tool set on, it stays idle.

## Enforce: A `PreToolUse` hook

[`hooks/validate-tasklist.sh`](../../hooks/validate-tasklist.sh) runs on every `TodoWrite`
call. It rejects the call, exit code 2, reason on stderr, so Claude sees why and can retry,
when:

- an item has no `content`,
- an item's `status` isn't `pending`, `in_progress`, or `completed`,
- more than one item is `in_progress`.

## Adopt this in a project

Needs the `agent-standards` submodule at `.claude/agent-standards` (see the root
[README](../../README.md#consuming-this-in-a-project)). Symlink the hook script, the same
pattern as `hooks/stop-recap.sh`:

```bash
mkdir -p .claude/hooks
cd .claude/hooks
ln -s ../agent-standards/hooks/validate-tasklist.sh validate-tasklist.sh
```

`.claude/settings.json` has no include mechanism, so the `env` and `hooks` keys can't come in
through an `@` import the way a doc can. Run the install script instead. It creates the
symlink, when it's missing, and merges the canonical fragment into the project's own
`.claude/settings.json`. It doesn't touch a key it doesn't own:

```bash
.claude/agent-standards/bin/install-tasklist-hook.sh
```

Safe to run again. Run it once more after a submodule bump that changes
`hooks/tasklist-hooks.settings.json`, and commit the result:

```bash
git -C .claude/agent-standards pull origin main
.claude/agent-standards/bin/install-tasklist-hook.sh
git add .claude/agent-standards .claude/settings.json
git commit -m "Bump agent-standards, refresh the task-list hook"
```

`env` and `hooks` values from a shared `.claude/settings.json` apply once each teammate trusts
the project folder. See [Claude Code's own docs on project trust](https://code.claude.com/docs/en/permissions#project-allow-rules-and-workspace-trust).
