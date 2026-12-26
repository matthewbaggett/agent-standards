---
name: hourly-qc
description: Run the hourly checklist, the lightest QC pass. It reads state only and runs no test suite. It checks that main is green, that no pull request has a red CI or a conflict, that a CI runner is up, and that no checklist run crashed. It then runs the project's own hourly tasks, files each regression, and records the result in the state file
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(vcs *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(bin/hourly*), Bash(.claude/agent-standards/bin/hourly*), Bash(.claude/hooks/project-state.sh *), Bash(bin/project-state.sh *), Read, Grep, Glob, Agent
---

Run the hourly checklist. A session that starts late runs it by itself. See
[Checklists.md](../../docs/Topics/Checklists.md) for the cadences, the lock, and the state keys.

**This pass finds problems and files them. It fixes none.** It writes to the tracker and to the
state file. It touches no code and no branch.

**Cost control.** A pass that finds nothing files no issue. It writes `ok` to the state file,
prints one line, and stops.

## Phase 1: Run the shared checks

Run the shared script. In `agent-standards`, the path is `bin/hourly-qc.sh`. In a consuming
project, the path is `.claude/agent-standards/bin/hourly-qc.sh`.

```bash
bin/hourly-qc.sh
```

It checks five things, with no test run:

| Check | A finding is |
|---|---|
| The newest CI run on `main` | A failed run |
| Each open pull request | A red CI, or a merge conflict |
| The CI runners | No runner is active or idle |
| The lock keys of the state file | A lock that ran out and stays, which means a run crashed |
| Each consumer in the registry (`agent-standards` only) | No restamp workflow, no `submodules: true` checkout, or no `check-wiring.sh --ci` step |

When every check passes, the output is the line `hourly-qc: ok`. Each other line is a finding.
Carry each finding into Phase 3. Read the lines, not only the exit code. A red or conflicted pull
request prints a line and exits 0. So does a consumer that the token cannot read. That line means
that no check ran. It does not mean that the consumer is clean. File no issue for it. Each other
finding, and each failed call, exits 1.

The cron run opens a pull request for each consumer gap. In a session, do not open one. Carry the
gap as a finding.

## Phase 2: Run the project's own tasks

Read `docs/hourly-qc.md` in the project root. With no such file, say so in one line, then go on.
Run each task in the way [the task format](../../docs/Topics/Checklists.md#the-task-format)
says. Keep every task light. An hourly task reads state and runs no long command.

## Phase 3: File what this pass found

File one issue for each finding. Write the body to a file. Then file it with
`vcs issue create`. The command lints the title and the body. See
[Forgejo-Scripts.md](../../docs/Topics/Vcs-Binary.md#run-it-directly).

A finding that an open issue already tracks gets a comment, not a second issue. Write `Still
present as of <date>, in the hourly-qc pass.` to a file. Then run
`vcs comment add <index> --body-file <file>`.

A red PR is the job of `pr-patrol`. A red `main` is the job of the triage loop. File the issue,
and let that work pick it up.

## Phase 4: Record the result

End every pass with one call. Use the helper that the install links to `.claude/hooks/`.

```bash
.claude/hooks/project-state.sh checklist-finish hourly ok         # nothing found
.claude/hooks/project-state.sh checklist-finish hourly findings   # filed or commented on an issue
.claude/hooks/project-state.sh checklist-finish hourly failed     # a phase could not run
```

The call writes the finish time and the result, and it removes the lock. `ok` and `findings`
reset the clock. `failed` does not, so the next session tries again after 15 minutes.

## Output

One line for a pass that found nothing: `hourly-qc: ok`. Otherwise one line for each finding,
with a link to the issue filed or commented on.
