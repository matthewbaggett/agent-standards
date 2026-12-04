---
name: tell-me-about-it
description: Answer a request for a topic status report with one table. Each row holds a topic, a status (ready, merged, busy, or not started), and a short description. Read the live state of each topic first. That covers the pull request, the CI word of its live head, the environment status, the linked sessions, and the tracker. Then add the threads the user didn't list, and end with the decisions only the user can make. Read-only. Use when the user types /tell-me-about-it, or asks for a status report on a list of topics.
argument-hint: "[topics, comma separated]   no topics = the threads of this conversation"
allowed-tools: Bash(git *), Bash(vcs *), Bash(curl -s *), Read, Grep, Glob, mcp__ccd_session_mgmt__list_sessions
---

This skill reports where each topic stands. It reads live state and prints one table. It only
reads. It never changes a pull request, a session, a deploy, a label, or a setting. It never
merges.

For a whole room, use `/status-of-the-room`. For a roadmap picture, use `/dev-land-it`. For a
list of the work not done yet, use `/whats-next`. This skill is the short answer for a list of
topics that the user names.

## 1. Find the topics

| The user gives | The topics are |
|---|---|
| A list in free text | One topic for each item. Keep the user's words as the topic name |
| Nothing | The threads of this conversation that are still open |

A topic is a feature, a pull request, an issue, an environment, a decision, or a thread. Merge
two items that name the same thing. Never drop an item the user listed.

## 2. Find the project facts

Never write a host name, a status address, or a tracker command from memory of another project.
Take each one from the project:

| Fact | Where it lives |
|---|---|
| The tracker command and the repo | The `CLAUDE.md` of the project. In a Forgejo project, `vcs` |
| The environments and their status address | The `CLAUDE.md`, or the docs it names. The usual form is a `status.json` for each environment |
| The room, its repos, and its sessions | `.claude/dev-session.yaml`, when it exists |
| The notes of earlier work | The memory directory in the system prompt, and the `TODO` files |

A fact that the project doesn't state is `unknown`. Say so in the row. Never guess it.

## 3. Read the live state

Never answer from memory or from a session's report alone. A note says what was true once. Read
each source now.

| Source | Read it with |
|---|---|
| A pull request | `vcs pr status <n>`: state, draft, mergeable, conflicts, CI word, head sha |
| The checks of that head | `vcs pr statuses <head-sha> --latest`. Use `vcs ci runs --sha <head-sha>` for the run |
| Whether a head landed | `git fetch origin`, then `git merge-base --is-ancestor <head> origin/main` |
| An issue | `vcs issue view <n>` |
| Open pull requests and issues | `vcs pr list`, `vcs issue list` |
| `main` CI | `vcs ci runs --branch main --limit 5` |
| An environment | The status address of the project, read with `curl -s`. Read the `revision` and the component states |
| A session | `mcp__ccd_session_mgmt__list_sessions` with `{"linked": true}` |
| A queue or a deploy | The status address, or the CI run that deploys. Name the run |

Rules for the reads:

1. **Read the CI word of the live head.** Take the head sha from `vcs pr status`. Never use the
   word that a session reported, and never use an older head.
2. **Pending is pending.** A run that hasn't ended isn't green. Say `pending`.
3. **A cancelled run of an older push isn't red.**
4. **Don't call a pull request green** until a watcher (`vcs pr watch`) exited 0, or you read the
   statuses of the live head and every required one says `success`.
5. **Ask each linked session once** only when the list can't tell you who owns a topic. A
   session that works on the topic has its number or name in its title or branch, or in the
   `Owner:` line or claim comment of the pull request.

## 4. Pick the status

Each row has exactly one status word. Test the words in this order, and take the first that holds.

| Status | It holds when | The check |
|---|---|---|
| merged | The head of the work is an ancestor of `origin/main` | `git merge-base --is-ancestor <head> origin/main` exits 0 |
| ready | A pull request exists, it isn't a draft, the CI word of its live head is `success`, and Forgejo can merge it | `vcs pr status <n>` says not draft, mergeable, and `success`, and a watcher exited 0 or the live statuses say `success` |
| busy | A session, a pull request, a deploy, or a queue works on it now | A linked session in the `working` state, a draft pull request, a pending run, or an open pull request that fails the `ready` test |
| not started | Nothing exists | No branch, no pull request, no session, and no issue in progress |

An open pull request with red CI, a conflict, or a draft flag is `busy`, never `ready`. Name the blocker in
the description. An issue with no work yet is `not started`. An environment topic is `merged`
when the status address serves the `revision` that contains the change, and `busy` while a
deploy runs.

## 5. Print the answer

Print this and nothing else around it:

1. One table with the columns **topic**, **status**, and **description**. One row for each
   topic, in the order the user gave. The description is one or two sentences. It names the
   pull request or issue with its title, the owner, and the blocker or the next step.
2. A block, **Additional threads**. Use the same table shape. List the threads that the
   user never named. Look in the conversation, the memory notes, the open pull requests, and
   the tracker. Add only a thread that stays open and matters. Cap the block at five rows.
   Write `none` when you find none.
3. A last block, **Decisions for you**. One line for each decision that only the user can make.
   Each line names the decision and your recommendation. Write `none` when no decision waits.

Where the harness has buttons, ask each decision with `AskUserQuestion`, with a one-line recap
first, as the project's button-question rule says. The line in the answer stays, so the answer
reads alone.

## Rules

- **Short.** One row for each topic. No prose around the table. No recap of what you read.
- **Name the work.** Give each pull request and issue as a link with its title. A bare number
  gives the reader too little.
- **Live over memory.** When a note and a live read disagree, the live read wins. Say that the
  note was stale.
- **Read-only.** Run no command that writes. Start no session. Change no label.
- **Name no project.** Take host names, addresses, and commands from the project, as step 2
  says.
