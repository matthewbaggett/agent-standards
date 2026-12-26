# Tool names

Call each tool by its full name. A tool from a Model Context Protocol (MCP) server has the form `mcp__<server>__<tool>`.
A short name such as `update_plan` fails with `No such tool available`. The error does not say that
the full name is `mcp__ccd_turn__update_plan`.

A deferred tool has no schema until you load it. Load it first with `ToolSearch`, and give the
full name: `select:mcp__ccd_session__start_session`. A call with no schema can carry wrong or
missing input.

The tool set depends on the app and on its version. Read the tool list of the session. Use the
tables as a guide to the full names, not as a list of what the session has.

## Task list and wrap-up

| Harness | Tool | Full name |
|---|---|---|
| Claude desktop app, Code tab | Task list | `mcp__ccd_turn__update_plan` |
| Claude desktop app, Code tab | Closing recap and next-step box | `mcp__ccd_turn__wrap_up` |
| Claude Code CLI, older model | Whole list in one call | `TodoWrite` |
| Claude Code CLI, `CLAUDE_CODE_ENABLE_TASKS=1` | One call for each change | `TaskCreate`, `TaskGet`, `TaskList`, `TaskUpdate` |

In the desktop app, use `mcp__ccd_turn__update_plan`, not `TaskCreate` or `TaskUpdate`. Send it
in the same message as another tool call. See [the desktop app
list](TaskList.md#the-desktop-app-list) for how open rows stay visible. See
[TaskList.md](TaskList.md) for the wiring of the other harnesses.

## Other tools in the desktop app

| Job | Full names |
|---|---|
| Start, hand off, and manage side sessions | `mcp__ccd_session__start_session`, `mcp__ccd_session__hand_off_to_session`, `mcp__ccd_session__dismiss_task`, `mcp__ccd_session__mark_chapter`, `mcp__ccd_session__list_start_targets` |
| List, read, and message sessions | `mcp__ccd_session_mgmt__list_sessions`, `mcp__ccd_session_mgmt__get_session`, `mcp__ccd_session_mgmt__list_events`, `mcp__ccd_session_mgmt__send_message` |
| Pull request status and monitor | `mcp__ccd_pr__get_status`, `mcp__ccd_pr__bind_pr`, `mcp__ccd_pr__set_monitor` |
| Show a pane to the user | `mcp__ccd_view__show_pane` |
| Terminal panel | `mcp__terminal__run_in_terminal`, `mcp__terminal__read_terminal`, `mcp__terminal__list_terminal_tabs` |
| Built-in browser | `mcp__Claude_Browser__navigate`, `mcp__Claude_Browser__read_page`, `mcp__Claude_Browser__get_page_text` |
| App settings | `mcp__ccd_settings__get_settings`, `mcp__ccd_settings__set_setting` |

`SendMessage`, `ToolSearch`, `Skill`, and `Agent` come with Claude Code itself. They have no prefix.

A skill that starts a session names the tool in full. See
[Parallel-Skills.md](Parallel-Skills.md) and [Dev-Session.md](Dev-Session.md).
