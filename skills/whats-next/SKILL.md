---
name: whats-next
description: Answer "so, what's next?" Comb the TODO files, the memory, the Forgejo tracker, and the session transcripts. Collate the work not done yet, including red PRs and merge conflicts. Show the list. Keep a git-excluded report to compare on the next run. Ask short questions about blockers, grouped by task. Then offer tasks to start in parallel, with a session count that fits the machine.
argument-hint: "[scope]  optional: a label, a milestone, or a path to narrow the sweep"
allowed-tools: AskUserQuestion, Bash(forgejo-*), Bash(bin/forgejo-*), Bash(vcs-*), Bash(bin/vcs-*), Bash(tools/forgejo/*), Bash(.claude/agent-standards/tools/forgejo/*), Bash(git *), Bash(rg *), Bash(date *), Bash(sysctl *), Bash(nproc *), Bash(uptime *), Bash(vm_stat *), Bash(free *), Bash(df *), Bash(docker info *), Bash(docker ps *), Bash(mkdir *), Bash(ls *), Read, Grep, Glob, Write, Edit, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__search_session_transcripts, mcp__ccd_session__start_session
---

Find the work that's still open and put it in front of the user. The answer to "what's next?"
sits in five places that don't talk to each other. A TODO file holds some of it. The memory
holds some. The tracker holds some. A session that died halfway holds the rest. This skill
reads all five, merges them, and says what to do.

**This skill runs in a consuming project.** It lives in `agent-standards`, but it runs in the
checkout of whatever project imported it. Never assume that project looks like `agent-standards`.
Check each path and script before you use it. A missing source isn't an error. Skip it and say
so in the report. See [Find the project first](#phase-0-find-the-project-first).

**Read-only, except for one file.** This skill writes the report file and nothing else. It
makes no commit, no branch, no PR, and no tracker write. It changes no code. It starts a
session only after the user selects a task in Phase 6.

**Forgejo (`git.grey.ooo`) is canonical. Never use `gh`.** A read goes through a script of
`tools/forgejo/`, such as `vcs-issue-list.sh` or `vcs-pr-list.sh`. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md). A project whose `origin` is
`github.com` is the one exception, and its own `CLAUDE.md` says so.

**Argument `$1` (optional):** a label, a milestone, or a path. Empty means everything.

## Checklist

- [ ] Found the project root, the script folder, and the report path
- [ ] Read the old report, if one exists
- [ ] Swept all five sources, and named each source that was missing
- [ ] Merged the findings into one list with one state for each task
- [ ] Wrote the new report, and compared it with the old one
- [ ] Showed the list
- [ ] Asked the blocker questions, grouped by task
- [ ] Offered tasks to start, with a session count that fits the machine

## Phase 0: Find the project first

Run these before anything else. Keep the answers.

| Fact | How to find it |
|---|---|
| Project root | `git rev-parse --show-toplevel` |
| Main checkout | The parent of `git rev-parse --path-format=absolute --git-common-dir`. A worktree shares the main checkout's report, so the report is the same in every worktree. |
| Forgejo scripts | `tools/forgejo/` if it exists, else `.claude/agent-standards/tools/forgejo/`. No folder means no tracker sweep. Say so. |
| Tracker host | `git remote get-url origin` |
| Project rules | Read `CLAUDE.md`. It may name a different tracker, a working agreement mode, or a TODO file. |
| Memory folder | `~/.claude/projects/<slug>/memory/`. The slug is the project root with each `/` and `.` changed to `-`. If the guess is wrong, list `~/.claude/projects/` and match on the folder name. |
| Report path | `<main checkout>/.whats-next/report.md` |

### Keep the report out of git

Make the report folder git-excluded once, without touching a tracked file. Never edit
`.gitignore`. A consuming project owns that file.

```bash
exclude="$(git rev-parse --path-format=absolute --git-common-dir)/info/exclude"
grep -qxF '/.whats-next/' "$exclude" || printf '/.whats-next/\n' >> "$exclude"
```

Then run `git status --short`. The folder must not show. If it does, stop and say why.

## Phase 1: Read the old report

If `<main checkout>/.whats-next/report.md` exists, read it first. Note when the old run
made it, and every task in it. Phase 4 uses it. With no old report, this is the first run.
Say so.

## Phase 2: Sweep the five sources

Run the independent reads in parallel. Take notes as you go. Each note needs the source, a
short title, and a pointer the user can follow (a path with a line, an issue link, a session
link).

| Source | What to read | What counts as open work |
|---|---|---|
| **TODO files** | `rg --files -g '*TODO*' -g '*todo*' -g 'ROADMAP*' -g 'PLAN*' -g '*Plan*'` and `rg -n -- '- \[ \]'` over `*.md`. Skip `node_modules`, `vendor`, and `.claude/worktrees`. | An unchecked box. A line that starts with `TODO` or `FIXME` in a plan file. Don't count a `TODO` inside source code. |
| **Memory** | Every file in the memory folder, starting from `MEMORY.md`. | A `project` memory that names pending work, a deadline, or a decision not made. A memory that records a finished fact isn't work. A memory can be old, so check the claim before you list it. |
| **Tracker** | `vcs-issue-list.sh --state open`, then `vcs-pr-list.sh --ci --limit 100`. | Every open issue that has no `⏳in-progress` claim and no `ignore` label. Every open PR. Skip a bot-owned tracking issue. |
| **PR health** | The same PR list. | A PR with red CI. A PR that conflicts with `main`. A PR that waits on a review. A draft. Each is a task. Write the task as `fix the PR`, not `merge the PR`. |
| **Transcripts** | `mcp__ccd_session_mgmt__list_sessions` with `include_archived: true` for this project, then `search_session_transcripts` for `TODO`, `next step`, `still need`, `blocked`, and `follow-up`. Open the last turns of any session that ended on an unfinished step. | A session that stopped mid-task. A follow-up someone named and nobody started. Skip a session whose work now sits in a merged PR. |

### Rules for the sweep

- **Check each claim as of today.** A TODO line, a memory, or a transcript can be months old.
  Look at the code, the tracker, or `git log` before you list the task. If someone finished the work,
  list it under *Done since the last run*, not as open work.
- **A claimed issue belongs to someone.** An issue with the `⏳in-progress` label is in
  flight. List it as *In flight*, with the claimant. Don't offer it in Phase 6.
- **A missing source isn't a failure.** Write `Skipped: no tracker scripts found` in
  the report. Don't guess what the source would have said.
- **No secrets in the report.** If a source holds a token or a key, name the file. Never copy
  the value. See [Secret-Capture.md](../../docs/Topics/Secret-Capture.md).

## Phase 3: Merge into one list

Many sources will name the same work. A TODO line, an issue, and a dead session can all be
one task. Merge them. Keep every pointer on the merged row.

Give each task exactly one state:

| State | Meaning |
|---|---|
| **Ready** | Nothing blocks it. A session can start now. |
| **Fix** | A PR with red CI, or a merge conflict. The fix is clear work. |
| **Blocked** | A decision or a fact is missing. Phase 5 asks about it. |
| **Waiting** | It waits on an event, such as a CI run, or a review. Nothing to decide. |
| **In flight** | Another session or person has claimed it. |

Order each group so the most useful task comes first:

1. A fix for a red `main`.
2. A PR that blocks other PRs.
3. A PR to fix, ordered by how close it's to mergeable.
4. A ready task that unblocks other tasks.
5. Everything else, oldest first.

## Phase 4: Write the report and compare

Write `<main checkout>/.whats-next/report.md`. Make the folder with `mkdir -p` first. Use
this shape:

```markdown
# What's next

Generated: 2026-11-08T18:42:00+00:00
Previous report: 2026-11-07T09:10:00+00:00 (or "none, first run")
Sources skipped: tracker scripts not found

## Changes since the previous report

- New: 3
- Done: 2
- Stalled (open in both reports, no change in 2 runs): 1

## Ready
| Task | Sources | Since | Note |
|---|---|---|---|

## Fix
| Task | Sources | Since | Note |
|---|---|---|---|

## Blocked
| Task | Blocker | Sources | Since |
|---|---|---|---|

## Waiting
## In flight
## Done since the last run
```

Rules for the comparison:

- Match a task to the old report by its pointer first (an issue number, a PR number, a path),
  and by its title second.
- Mark each task **new**, **unchanged**, **moved** (the state changed), **stalled** (the same
  state in two or more old reports), or **done** (in the old report, and finished now).
- Carry the *Since* date forward from the old report. A task that sat blocked for two weeks
  must still show two weeks.
- Use the real date and time from `date`. Don't guess.
- Replace the file. Keep no history. The file is a comparison point, not a log.

## Phase 5: Show the list, then ask about the blockers

Show the list first. Keep the reply short. Open with the counts: ready, fix, blocked,
waiting, in flight, and how many changed. Name the date and time of the report. Then give one
table for each state that has rows. Draw a picture only when the list is long enough that a
table hides the shape. See *Showing state* in the project's `CLAUDE.md`.

Then ask about the blockers. Rules:

- **Group by task.** One `AskUserQuestion` call holds the questions for one task, up to four.
  Make one call for each task, in the order of the list.
- **One decision for each question.** Give two to four concrete options. Each option states
  what it costs and what it unblocks. Put the recommended option first, with the reason in a
  few words.
- **Give enough context to answer cold.** The recap line says what the task is, what blocks
  it, and what the sources say. The user may not remember the task. Don't write "see the
  issue" alone.
- **Ask only what the user can decide.** If the code or a sensible default can settle it, take
  the default and say so. A question the user can't answer is noise.
- **Don't write the answer to the tracker.** This skill only reads. When an answer changes
  an issue, say which issue, and offer `/ask-me-questions` for the write-back.
- **Move the task.** An answered blocker turns *Blocked* into *Ready*. Update the report file
  to match, so the next run starts from the new state.

If nothing blocks a task, skip this phase and say so.

## Phase 6: Offer the tasks, and size the sessions

### Measure the machine

Measure it. Never assume a number. Use the tools that exist on this host.

| Resource | macOS | Linux |
|---|---|---|
| CPU cores | `sysctl -n hw.ncpu` | `nproc` |
| Load | `uptime` | `uptime` |
| Free memory | `vm_stat` (free + inactive pages × page size) | `free -m` (the *available* column) |
| Free disk | `df -h` on the filesystem that holds `.claude/worktrees` | the same |
| Open worktrees | `git worktree list` | the same |
| Container budget | `docker info --format '{{.NCPU}} {{.MemTotal}}'`, only if the project runs a dev stack for each worktree | the same |

Take the smallest of these ceilings:

```text
sessions = min( cores_free ÷ 2 ,  memory_free ÷ per_session_cost ,  disk_free ÷ checkout_size ,  ready_tasks_in_isolation ,  4 )
```

- **Cores free** is the core count minus the one-minute load, halved, because each session
  runs a gate, a linter, and a watcher.
- **Per session cost** is about 2 GB without a dev stack. If the project runs a container
  stack for each worktree, read the working footprint from the project's own notes, or from
  [`triage-loop` Phase 2](../triage-loop/SKILL.md#phase-2-count-the-beds). Use the
  working figure, not the idle one.
- **Checkout size** is the size of the repo, plus its dependencies. A full disk fails a
  `git worktree add` before any other limit binds.
- **Isolation** means no two offered tasks touch the same file. Compare the file lists of the
  PRs and the paths the issues name. Two tasks that touch one file count as one slot.
- **Cap of 4.** This is a default. A higher number needs the user's say.
- Subtract the sessions already running (`list_sessions`, and `git worktree list`).

State the result as a recommendation, with the numbers that set it. Example: "Recommend 3
sessions. Memory fits 5, cores fit 3, and four tasks are independent." If the result is
zero or one, say what binds, and offer one task.

### Offer the tasks

Build the offer from the *Ready* and *Fix* groups. Skip *In flight*, *Waiting*, and anything
still *Blocked*.

1. Use one `AskUserQuestion` with `multiSelect: true`. Open with a recap: the count, the
   recommended number of sessions, and what binds it.
2. Make one option for each task, up to four. Put the best tasks first. The label is the task
   title with its issue or PR link. The description is one line: the size, the files it
   touches, and what it unblocks.
3. Pre-recommend the number of sessions in the question text. Never pre-select an option.
4. Wait for the answer. If the user selects more tasks than the recommendation, start them
   anyway. Say once that this goes over the recommendation, and what binds.

### Start the sessions

For each selected task, call `mcp__ccd_session__start_session` with `initiation`
`user_asked`, `context` `fresh`, and a brief that holds:

- The task, in one sentence, with its issue or PR link.
- The files or area.
- What done looks like.
- The project's rule to follow (`CLAUDE.md`, and its working agreement mode for commits and
  pushes).
- For a *Fix* task, the PR index, and the order: read the CI log, fix, push, then watch.

Give each session its own worktree. Never start two sessions that write the same files.

When each session has started, update the report: move the task to *In flight*, and name the
session. Then end with the recap, the session links, and the report path.

## Mistakes this skill prevents

| Mistake | The rule that stops it |
|---|---|
| Listing finished work as open | Check each claim in the code and the tracker (Phase 2) |
| Using `agent-standards` paths in another project | Find the project first (Phase 0) |
| Committing the report | `info/exclude`, and a `git status` check (Phase 0) |
| Starting more sessions than the machine holds | Measure the ceilings (Phase 6) |
| Two sessions editing one file | The isolation test (Phase 6) |
| A question the user can't answer cold | A recap line in each question (Phase 5) |
| A report that forgets how long a task has waited | Carry the *Since* date forward (Phase 4) |
