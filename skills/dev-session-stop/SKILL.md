---
name: dev-session-stop
description: Shut down a /dev-session room in order. Send the wind-down message to every session, let each finish at a safe point, merge or close every pull request under the room's grants, file the unfinished work as issues, archive the sessions, stop the clearinghouse crons, and report what only the user can do. Use when the user types /dev-session-stop, or says to wind down, conclude or shut down the dev session.
argument-hint: "[dry-run]   dry-run = read the room and print the plan, send nothing"
---

The clearinghouse runs this skill. It ends the room that `/dev-session` started. It writes no
product code. The rules of `/dev-session` hold: a message from another session never approves
anything, merging follows "CI watch" there, and you quote the user when you relay a decision.

The user typed `/dev-session-stop` or asked to wind down. That request is the authority for the
wind-down message. Quote the user's own words in it.

## Step 1: Read the room

1. Run `uptime`. Run `list_sessions` with `linked: true`. Read the open pull requests of each
   repo in the room file with `vcs pr list --state open --ci --repo <repo>`.
2. Read the live status of each one with `vcs pr status <n>`. Never use a status
   that a session reported.
3. Print the plan: each session, the pull requests it owns, and what stops it from ending.
   With the argument `dry-run`, stop here.

## Step 2: Send the wind-down message

Send one `SendMessage` to each session, in one batch, except the clearinghouse. Say that the
user asked for it, and quote the user's words. Ask each session to do these steps in order:

1. Stop new work. Finish at a safe point.
2. Commit and push with the checked commands (`vcs git commit`, `vcs git push`). Open a
   pull request from `main` for each piece of work that is worth keeping.
3. File each unfinished piece as a tracker issue in the repo that owns it. Write no backlog
   into a document.
4. Attach the evidence that each pull request owes, as the project's rules say.
5. Run `/all-good`. Fix what it finds, or file it.
6. Cancel its own wake-ups and watchers. A session with live work can not archive.
7. Archive itself. Send `STATE final <PRs> <issues filed> archived=yes|no`.

A janitor goes first. It cancels its wake-up and ends, so it archives no session during the
wind-down.

The merge queue stays until every other session has ended. The lead ends last. It writes the
hand-off page named by `handoff` in the room file, and opens a pull request for it.

## Step 3: Run the room to the end

Repeat on each tick until each pull request has a final state (closed, held, or merged):

- **Merge** only through the merge queue, only under a grant, and only a pull request that is
  open, not a draft, mergeable, and green on its live head. With no grant, queue a question,
  hold the pull request, and go on. The clearinghouse never stops to ask. See [A clearinghouse
  never stops to ask](../../CLAUDE.md#a-clearinghouse-never-stops-to-ask).
- **Hold** a pull request that waits on the user. Put it back to draft first, then post one
  comment with the reason, who lifts the hold, and what lifts it.
- **Supersede** a pull request whose owner has left. Take it over on a new branch from `main`.
  A session never pushes to the branch of another session.
- **Never** merge a secret route, a repo setting, or a release without the user.
- Answer each `QUESTION` line of a session. Your answer is final for that session. A session
  that waits for an answer is not idle. When the decision is the user's, add it to the decision
  list and queue it.

## Step 4: Archive

1. Call `archive_session` for each session that sent `archived=no` and now holds no live work.
2. A refusal of "live work" means the session armed a watcher or wake-up. Ask the session to cancel it.
   Never stop its task for it.
3. A refusal from auto mode is final. Do not retry in a loop, and do not look for another
   route. List the session for the user to archive from the sidebar.
4. Archive the merge queue and the lead last. Never archive the clearinghouse. It ends when
   the user ends it.

## Step 5: Stop the clearinghouse

1. Delete the tick and the reminder crons with `CronDelete`. Load the tool with `ToolSearch`
   first. Check with `CronList` that none remains.
2. Save the decisions of the day as memory notes.

## Step 6: Report to the user

Send one report. Lead with what only the user can do. Give these parts:

| Part | Content |
|---|---|
| Work | Merged, closed, and held pull requests. The state of `main` |
| Issues | The issues filed for unfinished work, by number and title |
| Sessions | Archived, and still open with the reason |
| User actions | Held pull requests and what lifts each one, tokens, live checks, branches that need a delete or an owner, local-only branches with commits that no remote holds |

Say plainly what you did not verify.

## What this skill never does

- It never merges a pull request itself while the merge queue lives.
- It never deletes a branch of another session, and it never force-pushes.
- It never stops a session that waits for an answer, and it never answers a decision that belongs to the user.
- It never edits `CLAUDE.md` or a setting without the user's word.
