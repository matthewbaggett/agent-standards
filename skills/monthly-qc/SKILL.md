---
name: monthly-qc
description: Run the monthly checklist, a deep audit. It checks for drift between the standards and the project, pinned tool versions and the latest releases, the label and milestone set and the triage rules, and the README tables and the files. It then runs the project's own monthly tasks, files each regression, and records the result in the state file
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(vcs *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(.claude/hooks/project-state.sh *), Bash(bin/project-state.sh *), Bash(bin/install.sh *), Bash(.claude/agent-standards/bin/install.sh *), WebFetch, Read, Grep, Glob, Agent
---

Run the monthly checklist. A session that starts late runs it by itself. See
[Checklists.md](../../docs/Topics/Checklists.md) for the cadences, the lock, and the state keys.

**This pass finds problems and files them. It fixes none.** It switches no branch. It writes to
the tracker and to the state file.

Each phase compares two things that can drift apart. The list of comparisons is in
[the sync checks](../../docs/Topics/Checklists.md#the-sync-checks).

## Phase 1: Check for standards drift

In a consuming project, compare the submodule pin with the newest `main` of `agent-standards`.

```bash
git submodule status .claude/agent-standards
git -C .claude/agent-standards fetch origin main
git -C .claude/agent-standards rev-list --count HEAD..origin/main
```

A pin that lags by more than 30 commits is a finding. Run `.claude/agent-standards/bin/install.sh
--check` as well. A difference is a finding. In `agent-standards` itself, run `bin/install.sh
--check` and skip the pin check.

When the project keeps a changelog, a file or a `.changelog/` folder, read the entries since
the last pass. Name each entry that changes a rule the project follows. With no changelog, say
so in one line.

## Phase 2: Check pinned tool versions

Find each pinned tool version with `grep` over `.github/workflows/`, `tools/`, and the
project's own tool config files. The tools to check are Vale, `fj`, and `tea`. Read the newest release of each with `WebFetch`.
A pin that lags by a major or minor version is a finding. Name the pin, its file, and the newest
release.

| Tool | Releases |
|---|---|
| Vale | `https://github.com/errata-ai/vale/releases` |
| `fj` | `https://codeberg.org/forgejo-contrib/forgejo-cli/releases` |
| `tea` | `https://gitea.com/gitea/tea/releases` |

## Phase 3: Check the labels and the milestones

Read the label set with `vcs label list` and the milestone set with
`vcs milestone list`. Read the rules in
[the issue-triage skill](../issue-triage/SKILL.md). A label that a rule names and the repo lacks
is a finding. A label that no rule names and that no open issue uses is a finding too.

## Phase 4: Check the README tables

For each row of the skill table and the hook table in `README.md`, check that the file exists.
For each file in `skills/` and `hooks/`, check that a row names it. A missing row or a missing
file is a finding.

## Phase 5: Check each hook test

For each `hooks/*.sh` that has a `.test.sh` beside it, check that the CI workflow, or
`bin/worktree-scripts.test.sh`, runs that test. A test that nothing runs is a finding. A hook
with no test is a finding when the README says the hook has one.

## Phase 6: Run the project's own tasks

Read `docs/monthly-qc.md` in the project root. With no such file, say so in one line, then go on.
Run each task in the way [the task format](../../docs/Topics/Checklists.md#the-task-format)
says.

## Phase 7: File what this pass found

File one issue for each finding, in the way
[hourly-qc](../hourly-qc/SKILL.md#phase-3-file-what-this-pass-found) says. Group the findings of
one phase that share a fix into one issue. A finding that an open issue already tracks gets a
comment dated with the day, not a second issue.

## Phase 8: Record the result

```bash
.claude/hooks/project-state.sh checklist-finish monthly ok         # nothing found
.claude/hooks/project-state.sh checklist-finish monthly findings   # filed or commented on an issue
.claude/hooks/project-state.sh checklist-finish monthly failed     # a phase could not run
```

The call writes the finish time and the result, and it removes the lock. `failed` does not reset
the clock.

## Output

One line for each phase, with what it checked and what it found. Then the list of issues filed
or commented on, each with a link. A pass that finds nothing says so in one line.
