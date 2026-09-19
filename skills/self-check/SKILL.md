---
name: self-check
description: Check that a project importing this repo has the wiring right — the submodule, every symlink, the CLAUDE.md imports and quality-gate table, and the Vale-based ASD-STE100 lint if it's adopted. Run at initial setup, after a version bump, or whenever something about the setup itself seems wrong.
argument-hint: "(no arguments)"
allowed-tools: Bash(git *), Bash(tea *), Bash(php *), Read, Grep, Glob
---

# Self-check

This skill checks wiring, not rules — a broken symlink, an empty submodule, or a missing
import all fail silently, and nobody sees a working agreement that never loaded. Use it to
catch that class of problem. Don't use it to review whether a rule itself is a good rule — that
review is `/audit-docs`'s job, on the docs this repo produces, not the wiring that delivers them.

`hooks/check-wiring.sh` already runs this repo's cheapest half of this check automatically, on
every `SessionStart`, in any project that copied it. This skill covers the rest: the parts that
need judgement, or that only matter right after setup or a version bump.

## Step 1: find out which case this is

State whether the current project is `agent-standards` itself, or a project that imports it as
a submodule at `.claude/agent-standards`. Check `.gitmodules` for `agent-standards` to tell
them apart.

Run the steps below only for the pieces this project actually adopted — skip a piece it didn't,
such as a language/framework layer, or the Vale-based lint. State which pieces you skipped, and
why.

## Step 2: check the submodule and every symlink

Run `git submodule status .claude/agent-standards`, in a project that imports this repo. A line
with no `-` in front of the hash means the submodule checked out. A missing line, or a leading
`-`, is a real problem — run `git submodule update --init --recursive` to fix it.

For each command, skill, and hook the project links from `agent-standards`, run `ls -la` on its
folder. Each link must resolve to a real file or folder, not a broken one. List every broken
link, with its target path.

## Step 3: check the CLAUDE.md wiring

Read the project's own root `CLAUDE.md`. It must import `@.claude/agent-standards/CLAUDE.md`,
and any `languages/`/`frameworks/` layer the project uses. It must carry a "Quality gate" table
(or a link to an equivalent `docs/Topics/Testing.md`/`CI.md`) — see this repo's own
[README.md § Requirements on the consuming
project](https://git.grey.ooo/Grey.ooo/agent-standards#requirements-on-the-consuming-project).

## Step 4: check the session-start hooks, if adopted

`hooks/check-wiring.sh` is a copy, not a symlink — a stale copy misses whatever changed in this
repo's own version since it was last copied, so diff the project's copy against
`agent-standards/hooks/check-wiring.sh`'s current version. Check that
`hooks/check-workroot-branch.sh` resolves as a symlink, if the project adopted it. Read
`.claude/settings.json` for both under `SessionStart`.

## Step 5: check the Vale-based ASD-STE100 lint, if adopted

Check that the project's `bin/lint-prose-quality.php`, `bin/lint-prose.sh` and `.vale.ini` all
resolve. All three are symlinks into `.claude/agent-standards/tools/vale/`. A real file at any
of those three paths is a failure, not a pass — it means the project carries its own copy of a
shared linter, which drifts from the canonical one. Report it as such.

Run `php bin/lint-prose-quality.php --all`. State the hit count — every hit is real, since the
words-to-avoid table wraps its own example words in a code span, such as `` `however` ``, so
the check doesn't match its own example column as real prose.

Run `./bin/lint-prose.sh "A short test sentence."` to prove the script works. It needs `jq` as
well as Vale.

## Step 6: report

Report each check as passed, failed, or not adopted. State the exact fact for a failed check —
name a broken symlink's target path, don't only say a check failed. Fix a fact you can fix
directly with the file tools. Ask first, before you run a command that changes git state, such
as `git submodule update`.

## When to run this

Run this once, right after a project first adds `agent-standards`. Run it again after a
submodule bump that adds a new command, skill, hook, or tool. Run it whenever something about
this project's own setup, not the rules themselves, seems wrong — a missing command in the `/`
menu, a hook that never fires, or a stale `check-wiring.sh` copy that doesn't yet know about a
hook this repo added since.
