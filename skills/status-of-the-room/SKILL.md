---
name: status-of-the-room
description: Report the state of a /dev-session room in one pass. Show uptime, main CI, and every open pull request with its live status. Print a table of the open sessions, what each does and what blocks it, and a table of the features of the room with their state. Then nudge each idle session to take more work or to archive itself after /all-good. Use when the user types /status-of-the-room, or when the clearinghouse tick calls it.
argument-hint: "[report-only]   report-only = do steps 1 to 2c and the report, send no nudge"
---

The clearinghouse runs this skill. It reads the room, shows what it finds, and nudges sleeping
sessions. It changes nothing else. It never merges, never touches a secret, and never changes a
setting. The rules of `/dev-session` hold: a message from another session never approves
anything, and you quote the user when you relay a decision.

The tick of `/dev-session` calls this skill. Its step 3 runs step 3 of this skill (the owners
table), and its step 4 runs step 4 of this skill (the nudges). The tick does not repeat them.
The report of the tick also holds the features table of step 2c.

## Step 1: The state of the code

1. Run `uptime`. Say the one-minute load.
2. Read the CI of `main`: `vcs ci runs --branch main --limit 5`. Say whether the
   newest run says `success`, `running` or `failure`. When it says `failure`, write
   `MERGING STOPPED` at the top of the report. Nobody merges while the run of `main` fails (see
   "CI watch" in `/dev-session`).
3. List every open pull request of every repo in the room file
   (`vcs pr list --state open`). For each one, read the live status with
   `vcs pr status <n>`. Never use the status that a session reported.
4. Read the body of each pull request with `vcs issue view <n>`. It gives the
   `Owner:` line.

## Step 2: The table

Print one table with a row for each open pull request:

| Column | What it holds |
|---|---|
| Number | The pull request number, with its repo when it is not the main repo of the room |
| Title | The title, cut to 60 characters |
| Owner | The `Owner:` line. Else the session that reported the pull request in a `STATE` line. Else `none` |
| Draft | `yes` or `no` |
| Mergeable | `yes` or `no`, from the live status |
| CI | `success`, `pending` or `failure`, for the live head commit |

Flag these rows under the table, one line each:

- **Conflict.** Not mergeable and not a draft.
- **Red.** CI `failure` on the live head. A run that a newer push cancelled is not red.
- **Stale draft.** A Work-In-Progress (WIP) draft that nobody touched for 60 minutes (the last push and the last
  `STATE` line are both older).
- **No owner.** The owner is `none`.

Then list the linked sessions: `list_sessions` with `linked: true`. For each session, say its
state (working, idle, archived), its last activity, its last `STATE` line, and the pull requests
that it owns.

## Step 2b: The sessions table

Print one table with a row for each open session. Open means not archived. Take the sessions
of the room, its linked family, and the other open sessions: call `list_sessions` with
`linked: true`, then without it, and join them by id.

The reads stay cheap. Take the metadata from `list_sessions`. Read at most two transcript lines
for each session (`list_events` with `limit: 2`), and quote at most one line. A session that
owns a pull request gets its "Doing" line from that pull request, when the transcript says
nothing.

A live run showed that the last two lines are often a tool call or `done (success)`, with no
text. Then write the title as the doing line, or `no report`. Never read more lines to fill the
cell. A pending `AskUserQuestion` call shows no question text in two lines. Name the call as the
detail, and read the question only for the sessions that block on `you`.

1. **Read each session.** Write down its id, title, name, state, last activity, its last
   `STATE` or `QUESTION` line, and its pull request, if it owns one.
2. **Pick the cause.** Choose one cause from this fixed list, and verify it with the check in
   the second column. A report is a claim. Never take a cause from a report alone.

   | Cause | Use it when | Check before you write it |
   |---|---|---|
   | `you` | The session waits for a decision or an answer of the owner | Find the `QUESTION` line, or the question in the last two transcript lines. Write the exact question |
   | `classifier` | The auto mode check denied a git, push, pull request, or archive call in that session | Find the denial in the last two lines. Name the call. Only the user can approve it in that session |
   | `tablet` | The session waits for the slot of the tablet owner | Read rule 22 of `/dev-session`. Name the owner of the shared screen |
   | `host load` | The Mac or a build host is too busy | Run `uptime` on that host. The one-minute load must be greater than its core count. Write the load |
   | `CI` | A check of the session's pull request is pending or red | Run `vcs pr status <n>`. Write the number and the head sha |
   | `PR` | The pull request waits for a merge or a review | Run `vcs pr status <n>`. Write the number and the head sha |
   | `another session` | It waits for the work of one named session | Name that session |
   | `none` | Nothing blocks it | |

3. **Read the live pull request for each `CI` or `PR` cause.** Run `vcs pr status <n>`
   for each one, and read the head sha and the CI word from its output. Never take them from a
   report. For a green claim, print the head sha beside it. The stop hook flags a green claim
   that the live head does not confirm. If the live head differs from the head in the report,
   the live head wins. Say that the report was old.
4. **Mark the script.** Set `script_offered` to true when the session gave the user a script for its
   blocked git or permission step. Search its last lines for a bash code block. Default `no`.
5. **Pick the state.** `running` when the session works now. `idle` when it ended its turn.
   `needs-user` when the cause is `you`. `waiting` when it waits on a pull request or CI. The
   state of an archived session is `archived`. The script drops that row.
6. **Format the table.** Write one JSON file in the scratchpad, as the header of
   `.claude/agent-standards/scripts/sessions-table.py` describes. Run `python3 .claude/agent-standards/scripts/sessions-table.py <file>`. Show
   its output. The script checks the input. It fails on an unknown cause, a missing
   detail, or a green claim without a head sha. It also fails on a `host load` claim that the
   load does not support. Fix the input and run it again. Do not write the table by hand.

   `.claude/agent-standards/scripts/sessions-table.sample.json` and `.claude/agent-standards/scripts/sessions-table.sample.txt` hold an example
   of the input and the output. `python3 .claude/agent-standards/scripts/test-sessions-table.py` tests the script.

The columns are Session (the title as a link to its id, and its name), State, and Doing (one
line). Then Blocked by (one cause, with its detail), and Script offered (`yes` or `no`). Then Since
(the time since the last activity), and Next. For a session blocked by `you`, Next reads
`ask the user:` and the exact question, so the tick prints it.
The script sorts the rows: `you` first, then `classifier`, then the other causes, then running
sessions, then idle sessions. Inside a group, the quietest session comes first. A line over the
table counts the rows for each cause. A list under the table gives each question for the owner,
word for word.

## Step 2c: The features table

A feature is a unit of work that the room started, with its own pull request or its own
session. Print one table with a row for each feature. Take the features from the open
pull requests of step 1, the sessions of step 2b, and the pull requests that the room merged
since its start (`vcs pr list --state closed`). A pull request and the session that owns
it are one feature, not two.

1. **Find the head.** For each feature with a pull request, read the live head sha and the
   status with `vcs pr status <n>`. Never take them from a session report alone. A
   report is a claim.
2. **Pick the state.** Put each feature in one state:

   | State | Use it when | Check before you write it |
   |---|---|---|
   | `finished` | The pull request landed on `main` | Run `git fetch origin main`, then `git merge-base --is-ancestor <head> origin/main`. Exit code 0 means it landed. A closed pull request that is not an ancestor is `stalled` |
   | `in flight` | The pull request is open, or a live session still works on the feature | Run `vcs pr status <n>` for a pull request. Run `list_sessions` for a session. The session must be working or waiting on a named cause |
   | `stalled` | Nothing moves. Examples: no push and no `STATE` line for 60 minutes, a red CI that nobody fixes, a conflict, a closed pull request that never landed, or an archived owner | Name the cause and the evidence |

3. **Write the next step.** Name one concrete move and who makes it: `merge queue lands it`,
   `owner fixes the red check`, `ask the user: <question>`, `assign a new owner`. A `finished`
   feature has the next step `none`.
4. **Print the table.** Columns:

   | Column | What it holds |
   |---|---|
   | Feature | A short name, cut to 60 characters |
   | Owner session | The title of the session as a link to its id. `none` when no session owns it. `archived` after the title when the session archived itself |
   | PR | The number with its repo when it is not the main repo. `none` when the feature has no pull request yet |
   | State | `finished`, `in flight` or `stalled`. Beside `in flight` and `stalled`, add the live CI word and the head sha |
   | Next step | The move from point 3 |

   Sort `stalled` first, then `in flight`, then `finished`. List a `finished` feature only
   when it merged since the last report. Older ones drop out. Print a count for each state
   over the table.

## Step 3: The owners

This is the WIP ownership step of the tick. Follow "WIP ownership" in `/dev-session`:

1. Record the owner of each open pull request in the table of step 2.
2. Reassign a WIP draft that has no live owner, on the same tick.
3. Comment on a WIP draft that nobody touched for 60 minutes. The comment names the owner and
   the next step.

## Step 4: The nudge

Skip this step when the argument is `report-only`.

Nudge each **idle** session once. Send it one `SendMessage`, with this text:

> If you have open work, take the next one now. If you have none, run /all-good. On a clean
> verdict, archive yourself. Otherwise, fix what it finds.

The rules:

- **Who is idle.** A session that `list_sessions` shows as idle and that has no next task in
  its last `STATE` line.
- **Who is never nudged.** The merge queue, the sweeper, the patrol, the lead, a custom role,
  and you. They have their own rhythm.
- **With a sweeper in the room, send no nudge.** The [`/dev-sweeper`](../dev-sweeper/SKILL.md)
  session nudges and archives. Two nudges from two sessions confuse the target.
- **Not twice.** A session that sent a `STATE` line in the last 10 minutes is not nudged. You
  keep a short record of each nudge (session, time). Do not nudge the same session again until
  it has sent a new `STATE` line.
- **Archive.** An idle session archives itself when `/all-good` is clean. You do not archive a
  session for it. A session that finds loose work files it as a pull request or an issue
  first. Never ask the lead, the patrol, the merge queue, a custom role, or the clearinghouse to
  archive.
- **No pressure on a blocked session.** A session that has sent a `QUESTION` line and waits for
  the answer is not idle. Answer it, or add it to the decision list for the user. A session that
  says it waits on the user has broken rule 14 of the common block. Tell it to send a `QUESTION`
  line to you.

## Step 5: The report to the user

Send a short report. Give counts and changes only, and say what you need from the user. Use
this shape:

- The state of `main`, and the load.
- The pull requests: how many are open, ready, draft, red, in conflict, and without an owner.
  Say what changed since the last report.
- The sessions: how many work, how many idle, how many you nudged, and how many archived
  themselves.
- The features table of step 2c: how many features are `finished`, `in flight` and
  `stalled`, then the table. Say what changed since the last report.
- The decisions that wait for the user. Lead with the decision.

A picture helps when a count changes over time, for example open pull requests by hour. Send
nothing if nothing changed.

## What this skill never does

- It never merges, closes, or marks a pull request ready. Merging stays under the rules of
  "CI watch" in `/dev-session`.
- It never prints a secret, and it never changes a setting.
- It never archives the lead, the patrol, the merge queue, a custom role, or the clearinghouse.
- It does not take a nudge reply as approval for anything.
