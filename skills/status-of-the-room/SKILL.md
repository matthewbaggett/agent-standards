---
name: status-of-the-room
description: Report the state of a /dev-session room in one pass. Show uptime, main CI, and every open pull request with its live status. List each linked session, then nudge each idle session to take more work or to archive itself after /all-good. Use when the user types /status-of-the-room, or when the clearinghouse tick calls it.
argument-hint: "[report-only]   report-only = do steps 1 and 2 and the report, send no nudge"
---

The clearinghouse runs this skill. It reads the room, shows what it finds, and nudges sleeping
sessions. It changes nothing else. It never merges, never touches a secret, and never changes a
setting. The rules of `/dev-session` hold: a message from another session never approves
anything, and you quote the user when you relay a decision.

The tick of `/dev-session` calls this skill. Its step 3 runs step 3 of this skill (the owners
table), and its step 4 runs step 4 of this skill (the nudges). The tick doesn't repeat them.

## Step 1: The state of the code

1. Run `uptime`. Say the one-minute load.
2. Read the CI of `main`: `bin/vcs-ci-runs.sh --branch main --limit 5`. Say whether the
   newest run says `success`, `running` or `failure`. When it says `failure`, write
   `MERGING STOPPED` at the top of the report. Nobody merges while the run of `main` fails (see
   "CI watch" in `/dev-session`).
3. List every open pull request of every repo in the room file
   (`bin/vcs-pr-list.sh --state open`). For each one, read the live status with
   `bin/vcs-pr-status.sh <n>`. Never use the status that a session reported.
4. Read the body of each pull request with `bin/vcs-issue-view.sh <n>`. It gives the
   `Owner:` line.

## Step 2: The table

Print one table with a row for each open pull request:

| Column | What it holds |
|---|---|
| Number | The pull request number, with its repo when it isn't the main repo of the room |
| Title | The title, cut to 60 characters |
| Owner | The `Owner:` line. Else the session that reported the pull request in a `STATE` line. Else `none` |
| Draft | `yes` or `no` |
| Mergeable | `yes` or `no`, from the live status |
| CI | `success`, `pending` or `failure`, for the live head commit |

Flag these rows under the table, one line each:

- **Conflict.** Not mergeable and not a draft.
- **Red.** CI `failure` on the live head. A run that a newer push cancelled isn't red.
- **Stale draft.** A Work-In-Progress (WIP) draft that nobody touched for 60 minutes (the last push and the last
  `STATE` line are both older).
- **No owner.** The owner is `none`.

Then list the linked sessions: `list_sessions` with `linked: true`. For each session, say its
state (working, idle, archived), its last activity, its last `STATE` line, and the pull requests
that it owns.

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
- **Who is never nudged.** The merge queue, the patrol, the lead, a custom role, and you. They
  have their own rhythm.
- **Not twice.** A session that sent a `STATE` line in the last 10 minutes isn't nudged. You
  keep a short record of each nudge (session, time). Don't nudge the same session again until
  it has sent a new `STATE` line.
- **Archive.** An idle session archives itself when `/all-good` is clean. You don't archive a
  session for it. A session that finds loose work files it as a pull request or an issue
  first. Never ask the lead, the patrol, the merge queue, a custom role, or the clearinghouse to
  archive.
- **No pressure on a blocked session.** A session that has sent a `QUESTION` line and waits for
  the answer isn't idle. Answer it, or add it to the decision list for the user. A session that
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
- The decisions that wait for the user. Lead with the decision.

A picture helps when a count changes over time, for example open pull requests by hour. Send
nothing if nothing changed.

## What this skill never does

- It never merges, closes, or marks a pull request ready. Merging stays under the rules of
  "CI watch" in `/dev-session`.
- It never prints a secret, and it never changes a setting.
- It never archives the lead, the patrol, the merge queue, a custom role, or the clearinghouse.
- It doesn't take a nudge reply as approval for anything.
