---
name: daily-qc
description: Run the daily checklist, a light QC pass. It runs the hourly checks, then looks for a pull request stalled for days, a state file that doesn't match the repo, and an install that doesn't match the submodule. It then runs the project's own daily tasks, files each regression, and records the result in the state file
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(bin/hourly*), Bash(.claude/agent-standards/bin/hourly*), Bash(bin/install.sh *), Bash(.claude/agent-standards/bin/install.sh *), Bash(.claude/hooks/project-state.sh *), Bash(bin/project-state.sh *), Read, Grep, Glob, Agent
---

Run the daily checklist. A session that starts late runs it by itself. See
[Checklists.md](../../docs/Topics/Checklists.md) for the cadences, the lock, and the state keys.

**This pass finds problems and files them. It fixes none.** It switches no branch. It writes to
the tracker and to the state file.

## Phase 1: Run the hourly checks

Run the shared script of [hourly-qc](../hourly-qc/SKILL.md#phase-1-run-the-shared-checks). A
daily pass includes the hourly pass, so a quiet day still gets one. Carry each finding into
Phase 6.

## Phase 2: Find a stalled pull request

List the open pull requests with `forgejo-pr-list.sh`. For each one, read the time of its last
event with `forgejo-issue-timeline.sh <index>`. Column 2 is the time. A pull request with no
event for 3 days has stalled. A draft counts too. A stalled pull request is a finding. Name the
index, the title, and the days of silence.

## Phase 3: Check the state file and the repo

```bash
.claude/hooks/project-state.sh validate
```

Exit 0 is a pass. Exit 1, 3, or 4 is a finding. Say which. Then compare two keys with the repo.

| Key | Compare with | A finding is |
|---|---|---|
| `working_agreement.mode` | The mode that `CLAUDE.md` states | The two differ |
| `checklist.*.lock_until` | The clock | A lock that ran out and stays |

An unset key isn't a finding.

## Phase 4: Check the install

Run the installer in check mode. In `agent-standards`, the command is `bin/install.sh --check`.
In a consuming project, the command is `.claude/agent-standards/bin/install.sh --check`. A
difference is a finding. Quote the first lines of its output. The fix is to run the installer
without `--check`. That step isn't part of this pass.

## Phase 5: Run the project's own tasks

Read `docs/daily-qc.md` in the project root. With no such file, say so in one line, then go on.
Run each task in the way [the task format](../../docs/Topics/Checklists.md#the-task-format)
says.

## Phase 6: File what this pass found

File one issue for each finding, in the way
[hourly-qc](../hourly-qc/SKILL.md#phase-3-file-what-this-pass-found) says. A finding that an
open issue already tracks gets a comment dated with the day, not a second issue.

## Phase 7: Record the result

```bash
.claude/hooks/project-state.sh checklist-finish daily ok         # nothing found
.claude/hooks/project-state.sh checklist-finish daily findings   # filed or commented on an issue
.claude/hooks/project-state.sh checklist-finish daily failed     # a phase could not run
```

The call writes the finish time and the result, and it removes the lock. `failed` doesn't reset
the clock.

## Output

One line for each phase, with what it checked and what it found. Then the list of issues filed
or commented on, each with a link. A pass that finds nothing says so in one line.
