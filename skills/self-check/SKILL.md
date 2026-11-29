---
name: self-check
description: Check that a project importing this repo has the wiring right (the submodule, every symlink, the CLAUDE.md imports and quality-gate table, and the Vale-based ASD-STE100 lint, if it's adopted). Run at initial setup, after a version bump, or whenever something about the setup itself seems wrong.
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(.claude/hooks/project-state.sh *), Bash(bin/project-state.sh *), Bash(vcs *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(php *), Read, Grep, Glob
---

# Self-check

This skill checks wiring, not rules. A broken symlink, an empty submodule, or a missing import
all fail, and nobody sees a working agreement that never loaded. Use this skill to
catch that class of problem. Don't use it to judge whether a rule is a good rule. That job
belongs to `/audit-docs`, on the docs this repo produces, not the wiring that delivers them.

`hooks/check-wiring.sh` already runs this repo's cheapest half of this check automatically, on
every `SessionStart`, in any project that copied it. This skill covers the rest: the parts that
need judgement, or that only matter right after setup or a version bump.

## Step 1: Find out which case this is

State whether the current project is `agent-standards` itself, or a project that imports it as
a submodule at `.claude/agent-standards`. Check `.gitmodules` for `agent-standards` to tell
them apart.

Run the steps below only for the pieces this project actually adopted. Skip a piece it didn't
adopt, such as a language/framework layer, or the Vale-based lint. State which pieces you
skipped, and why.

## Step 2: Check the submodule and every symlink

Run `git submodule status .claude/agent-standards`, in a project that imports this repo. A line
with no `-` in front of the hash means the submodule checked out. A missing line, or a leading
`-`, is a real problem. Run `git submodule update --init --recursive` to fix it.

For each command, skill, and hook the project links from `agent-standards`, run `ls -la` on its
folder. Each link must resolve to a real file or folder, not a broken one. List every broken
link, with its target path.

## Step 3: Check the CLAUDE.md wiring

Read the project's own root `CLAUDE.md`. It must import `@.claude/agent-standards/CLAUDE.md`,
and any `languages/`/`frameworks/` layer the project uses. It must carry a "Quality gate" table
(or a link to an equivalent `docs/Topics/Testing.md`/`CI.md`): see this repo's own
[README.md § Requirements on the consuming
project](https://git.grey.ooo/Grey.ooo/agent-standards#requirements-on-the-consuming-project).

## Step 4: Check the session-start hooks, if adopted

Run `.claude/agent-standards/bin/install.sh --check`. It reports a stale copy of
`hooks/check-wiring.sh`, a missing hook symlink, a missing `.claude/settings.json` entry, and a
submodule bump with no install run since. State each line it prints. A project with no
`bin/install.sh` has an old pin. Tell the user to bump it.

`hooks/check-wiring.sh` is a copy, not a symlink. The installer's check covers a stale copy. On
an old pin, diff the project's copy with `agent-standards/hooks/check-wiring.sh`'s current
version by hand. Check that
`hooks/check-workroot-branch.sh` resolves as a symlink, if the project adopted it. Read
`.claude/settings.json` for both under `SessionStart`.

## Step 4a: Check the git hooks work

Run `.claude/agent-standards/bin/check-git-hooks.sh`. It checks that `pre-commit` and
`pre-push` exist, that each is executable, that `HK=0` isn't set, and that hk starts. A failure
is a failed check. State the fault line it prints. The fix is `mise install && mise run hooks`.
A project with no `hk.pkl` and no `git-hooks/` is "not adopted."

## Step 4b: Check the session scripts

The installer also wires four session scripts. See
[Session-Scripts.md](../../docs/Topics/Session-Scripts.md). The `--check` run in Step 4 already
reports a missing link or a missing `.claude/settings.json` entry. Add these checks by hand:

- `.claude/hooks/refresh-main.sh`, `reap-stacks.sh`, `headroom.sh`, and `stop-stack.sh` each
  resolve as a symlink into `bin/` of `agent-standards`, and the target is executable. A real
  file at one of those paths is a failure, for the same reason as in Step 5.
- `.claude/settings.json` runs the first three under `SessionStart`, and `stop-stack.sh` under
  `SessionEnd`. Each entry has a `timeout`.
- Run `echo '{}' | .claude/hooks/headroom.sh; echo $?`. Each script must print `0`. A hook that
  exits non-zero breaks a session start.

The installer also links four worktree scripts: `worktree-create.sh`, `worktree-remove.sh`,
`worktree-fleet.sh`, and `worktree-common.sh`. No hook runs them. Check that each one resolves
as a symlink into `bin/` of `agent-standards`, and that the target is executable. Run
`.claude/hooks/worktree-fleet.sh reap --quiet --dry-run </dev/null; echo $?`. It must print `0`
and nothing else.

State a project with no `bin/refresh-main.sh` in its `agent-standards` as an old pin. State a
project with no `bin/worktree-fleet.sh` the same way.

## Step 4c: Check the project state file

The installer links `project-state.sh` into `.claude/hooks/`, next to `worktree-create.sh`. Check
that it resolves as a symlink into `bin/` of `agent-standards`, and that the target is
executable. State a project with no `bin/project-state.sh` in its `agent-standards` as an old
pin.

Run `.claude/hooks/project-state.sh validate; echo $?`. In this repo, run
`bin/project-state.sh validate; echo $?`. Report the result with its exit code:

| Exit | Meaning | Report | Fix |
|---|---|---|---|
| 0 | The file is valid | Passed | None |
| 3 | The file is missing | Failed: missing, exit 3 | Run `.claude/hooks/project-state.sh init` |
| 1 | The file has a bad line | Failed: malformed, exit 1 | Print the line that the helper names. Ask before you edit the file |
| 4 | The schema is stale | Failed: stale schema, exit 4 | Ask before you change the file. The file and the helper disagree on `schema_version` |

Any other exit code is a failure. State the code and the helper's message. See
[Worktree-Fleet.md](../../docs/Topics/Worktree-Fleet.md) for the file and its keys.

## Step 4d: Check the pipeline docs

Skip this step in a project with no `.github/workflows/` folder. Say so.

Check that `bin/check-pipeline-docs.sh` resolves as a symlink into `scripts/` of
`agent-standards`, and that the target is executable. State a project with no
`scripts/check-pipeline-docs.sh` in its `agent-standards` as an old pin.

Run `bin/check-pipeline-docs.sh drift; echo $?`. Each output line names a workflow, its doc,
and the fault. Exit 0 means every workflow has a true doc. A line that says `no doc` means the
project never adopted the shared document. The fix is `/ci-pipeline-docs`. It writes the doc
and the diagrams from the template at `templates/ci-pipeline-doc.md`. See
[CI-Pipelines.md](../../docs/Topics/CI-Pipelines.md).

## Step 4e: Suggest the clone address

Run `.claude/agent-standards/tools/clone-address.sh <host> <owner/repo>`. Use the host and the
repo of the `origin` remote. In `agent-standards` itself, the path is `tools/clone-address.sh`.
The script runs `ssh -T git@<host>`. State the address it prints.

| Output | What to tell the user |
|---|---|
| An `ssh://` or `git@` address | SSH works. Suggest this address first for each clone and each `git submodule add`. The HTTPS address can ask for a password |
| An `https://` address | The SSH check failed, or `ssh` is missing. Suggest the HTTPS address. Say that SSH didn't work |

If `origin` or a submodule already uses HTTPS and SSH works, say so. Offer
`git remote set-url origin <address>`. Don't run it without a yes.

## Step 5: Check the prose-quality lint, if adopted

Check that the project's `bin/lint-prose-quality.php`, `bin/lint-prose.sh` and `.vale.ini` all
resolve. All three are symlinks into `.claude/agent-standards/tools/vale/`. A real file at any
of those three paths is a failure, not a pass. It means the project carries its own copy of a
shared linter, which drifts from the canonical one. Report it as such.

Run `php bin/lint-prose-quality.php --all`. State the hit count. Every hit is real. The
words-to-avoid table wraps its own example words in a code span, such as `` `however` ``. That
keeps the check from matching its own example column as real prose.

Run `./bin/lint-prose.sh "A short test sentence."` to prove the script works. It needs `jq` as
well as Vale.

## Step 6: Check the vector image lint, if adopted

Check that the project's `bin/lint-svg.sh` resolves as a symlink into
`.claude/agent-standards/tools/svg/`. A real file at that path is a failure, for the same reason
as in Step 5.

Run `./bin/lint-svg.sh`. State the number of blocking faults and advisory notes. Every blocking
fault is an image that a browser can't show.

## Step 7: Check the pipeline checks, if adopted

Read the [pipeline checklist](../../README.md#enforce-the-version-control-rules-in-the-pipeline-recommended).
For each row, check three facts:

- The script resolves as a symlink into `.claude/agent-standards/scripts/`, `tools/`, or
  `hooks/`. A real file at that path is a failure, for the same reason as in Step 5.
- A workflow in `.github/workflows/` runs it. Search for the script name.
- The project's branch protection requires the job. List the rules with
  `vcs protection list main`. A job that no rule requires is a failure, not a pass.

Also check the `Bash` hook gap. `hooks/vcs-guard.sh` doesn't read a call to the Forgejo
Model Context Protocol tool. If the project uses that tool, the attribution rows in the
checklist must be present. Without them, the rule has no enforcement for that path. State that
fact.

## Step 8: Report

Report each check as passed, failed, or not adopted. State the exact fact for a failed check.
Name a broken symlink's target path, and don't only say a check failed. Fix a fact you can fix
directly with the file tools. Ask first, before you run a command that changes git state, such
as `git submodule update`.

## When to run this

Run this once, right after a project first adds `agent-standards`. Run it again after a
submodule bump that adds a new command, skill, hook, or tool. Run it whenever something about
this project's own setup seems wrong, not the rules themselves. Examples: a missing command in
the `/` menu, a hook that never fires, or a stale `check-wiring.sh` copy that doesn't yet know
about a hook this repo added since.
