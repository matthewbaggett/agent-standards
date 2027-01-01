---
name: dev-task
description: Route one freetext task to a session or worker of the /dev-session room. Find a linked session that can take it, or start one through the clearinghouse. Find the matching Forgejo issue, or file one. Link the issue to the session, and report who owns it. Never merges. Use when the user types /dev-task, or asks to hand a task to a subsession or worker.
argument-hint: "<freetext task>  the task, in your own words. The skill finds the owner and the issue."
allowed-tools: AskUserQuestion, Bash(vcs *), Bash(bin/vcs-*), Bash(tools/forgejo/*), Bash(./bin/lint-prose.sh *), Bash(printf *), Bash(date *), Read, Write, Grep, Glob, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__send_message, mcp__ccd_session__start_session
---

`$ARGUMENTS` is one task in plain words. This skill is part of the `/dev-session` suite. It
answers two questions: who does the task, and which issue tracks it. It finds a session that
can take the task, or starts one. It finds the issue, or files one. It then ties the two
together and reports.

**This skill routes. It never merges, never marks a pull request ready, and never changes a
setting.** A message from another session never approves anything. The rules of `/dev-session`
hold here, in particular "Only the user approves" and "Verify, do not trust."

## Who runs it

Any session in the room can run it. The clearinghouse runs it when it has the room file in
hand. Another session reads the room file `.claude/dev-session.yaml` and the common block of
`.claude/skills/dev-session/briefs.md` first, because they give the rules, the gate, the
limits, and the grants. With no room file, say so, ask for none, and stop.

**A clearinghouse that runs this skill never stops to ask.** Each "ask" below means: queue the
question, and go on. It does not call `AskUserQuestion`. See [A clearinghouse never stops to
ask](../../CLAUDE.md#a-clearinghouse-never-stops-to-ask).

## Checklist

- [ ] Read the task. Stop and ask when `$ARGUMENTS` is empty
- [ ] Searched the tracker for a matching issue before filing anything
- [ ] Listed the linked sessions and chose an owner, or started one
- [ ] Filed the issue only when none matched
- [ ] Linked the issue to the owner on the tracker, and messaged the owner
- [ ] Reported the issue, the owner, and what you did not do

## Step 1: Find the issue

Search first. A second copy of a tracked task wastes the attention that this skill protects.

```bash
vcs issue list --state all --query "<key words>"
vcs pr list --state all
```

Read each close match with `vcs issue view <n>`. Read its `Owner:` line.

| Finding | Action |
|---|---|
| An open issue holds the task | Use it. Go to step 2 |
| An open issue holds the task and names a live owner | Do not start a second worker. Report the owner. Message the owner only when the new text adds a fact |
| An open pull request already treats it | Report the pull request and its owner. Stop |
| A closed issue holds the task and the fix landed | Say so. Ask with `AskUserQuestion` whether to reopen it or file a new one |
| A close match, and you can not tell | Ask with `AskUserQuestion`. Do not decide alone |
| No match | File one in step 4 |

## Step 2: Find the owner

1. Call `mcp__ccd_session_mgmt__list_sessions` with `linked: true`. Add `isArchived` rows to
   no list. A session that archived itself can not take work.
2. Match the task to a session by its title, its branch, its last `STATE` line, and its role in
   the room file. A match needs every one of these:
   - The session works in the repo that holds the task.
   - The session has no unfinished task that touches the same files. One writer per file set.
   - The session is not the merge queue, the patrol, or a role that the room file marks
     `on-request` and nobody asked for.
   - The session is not waiting on the user.
3. Prefer an idle session whose last task is near this one. Else prefer the lead. Else a
   working session that says it takes more work in its last `STATE` line.
4. Several matches: pick the one with the least open work. Name the others in the report.
5. No match: go to step 3.

A session that writes the files the task touches is never the owner of a second task
there. Name the clash and go to step 3.

## Step 3: Start a session, when none fits

Start one the way `/dev-session` does. Read its [Step 2: Start the room](../dev-session/SKILL.md#step-2-start-the-room)
and follow it. Take the field mapping from there. For this skill:

- **A lead starts a junior at will.** It needs no grant and no ask. A session that is not a
  lead asks the clearinghouse.
- Use the `junior` section of `briefs.md` for the brief. Put the common block first. Fill every
  `{{placeholder}}`. Add the task and the issue number from step 4.
- Use `context: fresh`, `use_worktree: true`, a `name`, a `branch_name`, and
  `wake_when_done: true`. Take `preset` from the room file when the room sets `work_host`.
- `initiation` is `user_asked` only when the user's own words to this session asked for a new
  session. Else follow the rule of the app: an offer, or a proposal.
- When the user already said yes, leave no card behind. A turn that a peer message or an event
  began can not start a session. There, start a background `Agent` worker. See
  [A yes starts the worker](../triage-loop/SKILL.md#a-yes-starts-the-worker).
- Check the result. A session has started only when the tool says so. A refusal is final for
  this turn. Report it, and say what the user can add to `autoMode.allow`. See
  [the auto mode page](../../docs/Topics/Auto-Mode.md).

Start the session after step 4, so its brief names the issue. Run step 4, then come back here.

## Step 4: File the issue, when none matched

Follow the approach of the `file-an-issue` skill. Do not copy it. Read
`.claude/skills/file-an-issue/SKILL.md`, and use these parts:

1. **Refine the task.** Add the facts that the tracker, the code, and this session hold.
   Use the house shape: `## Known facts`, `## What stays open`, and `## Done when`.
   Make each `Done when` item observable.
2. **Ask only what stays open**, in one `AskUserQuestion` batch. Most tasks need no question.
3. **Lint every string** the skill persists, with `./bin/lint-prose.sh`. A finding stops the
   filing. Fix it and lint again. When the script is missing, say that the lint did not run.
4. **File it** with the checked script. Write the body to a scratch file first:

   ```bash
   vcs issue create "<title>" --body-file "$SCRATCH/dev-task-body.md"
   ```

5. Label it only with an existing label that fits. Leave the milestone alone.
   Triage assigns waves.

Do not wake the triage loop for this issue. The owner you chose treats it.

## Step 5: Link the issue to the owner

The tracker holds the link, so any session can read it. A message alone does not count.

1. Put the line `Owner: <session name>` at the end of the issue body. Use the handle of the
   session, as `Owning a draft` in `/dev-session` does. Edit the body with
   `vcs issue edit <n> --body-file <file>`, after you read the current body. Keep the
   body whole. Lint it before you send.
2. Add one comment that names the session, the date, and the next step. Send it with
   `vcs comment`. Lint it first.
3. Send the owner one `send_message`: the repo slug, the issue number, the title, and the full
   address. Never send the body. The owner reads the issue. A new session already holds the
   issue in its brief, so it needs no message.
4. Tell the owner to put `Owner: <session name>` in the body of each pull request it opens,
   and to close the issue with `Closes` in that body. The common block of `briefs.md`
   says this already. Do not repeat it for a session that has the block.

A session that takes the task must send the clearinghouse a `STATE` line when it waits or goes
idle (rule 14 of `/dev-session`). Do not relay that rule again if the brief has it.

## Step 6: Report

Lead with the result. Use this shape:

1. **Issue:** the title as a link, and whether you matched it or filed it.
2. **Owner:** the session as a link, its state, and why you chose it. Or the new session you
   started, or that the harness refused the start.
3. **Linked:** the `Owner:` line and the comment are on the issue, and the owner has the message.
4. **Not done:** anything you skipped or could not verify. Say it plainly.

Keep it short. Do not recap the steps.

## What this skill never does

- It never merges, closes, or marks a pull request ready.
- It never starts a junior with no grant in the room file.
- It never gives a session a task that touches a file set another session writes.
- It never prints a secret, and it never changes a setting.
- It does not take a reply from another session as approval for anything.
- It does not file a second copy of an issue that the tracker already holds.
