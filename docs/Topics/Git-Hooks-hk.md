# Git hooks with hk and mise

[hk](https://hk.jdx.dev) runs git hooks. [mise](https://mise.jdx.dev) installs hk and the tools
the hooks call. Together they lint each commit and test each push, on the changed files only.

This is the recommended setup for a project that imports agent-standards. The user opts in. A session never installs a hook. See
[Suggested git hooks](VCS.md#suggested-git-hooks-opt-in) for why.

## What runs and when

| Hook | Steps | Scope |
|---|---|---|
| `pre-commit` | ShellCheck, markdownlint, the prose lint (Markdown and code comments) | The staged files |
| `pre-push` | The unit tests that cover the changed files | The files the push changes |

No step changes a file. A step that fails blocks the commit or the push. The vcs-guard hook
refuses `--no-verify`, so a session fixes the finding. It does not skip the hook.

## Install in agent-standards

```bash
mise install
mise run hooks
```

`mise install` reads `mise.toml` and installs hk, pkl, ShellCheck, markdownlint-cli2, Vale, jq,
and Go. `mise run hooks` runs `hk install`. Run it once. The hooks cover every worktree of the
repo, because worktrees share the git hooks.

Do not also run `git-hooks/install.sh`. Both set up the same two hooks. That script sets
`core.hooksPath`, and then hk's hooks never run. If you ran it before, undo it first with
`git-hooks/install.sh --uninstall`. hk replaces the old scripts in this repo. The old scripts
stay for a project with no mise.

## Which tests run on a push

`scripts/changed-tests.sh` maps each changed file to its tests. A file runs the test that sits
next to it, named `<name>.test.sh`. A shared library runs every test that sources it. A Go
change in `tools/` runs `go test ./...`. A file with no test, such as a Markdown file, runs
nothing.

```bash
scripts/changed-tests.sh --list tools/forgejo/vcs-lib.sh
scripts/changed-tests.sh bin/install.sh
```

When you add a test for a script that has no sibling `<name>.test.sh`, add its mapping to the
`case` in `scripts/changed-tests.sh`.

## Adopt it in a consuming project

1. Copy [templates/hk.pkl](../../templates/hk.pkl) to the project root as `hk.pkl`.
2. Merge [templates/mise.toml](../../templates/mise.toml) into the project's `mise.toml`.
3. Write the `pre-push` test command in `hk.pkl`. The project owns it, because only the project
   knows which test covers which path. Run only the tests that cover `{{files}}`.
4. Run `mise install`, then `mise run hooks`.
5. Add the commands to the quality gate table in the project's `CLAUDE.md`.

Delete the `prose` step if the project has not adopted the
[prose lint](../../README.md#prose-style-linting-with-vale-optional).

`hk install` overwrites a hook of the same name in `.git/hooks/`. Look at those hooks first. A
project that sets `core.hooksPath` must unset it, or hk's hooks never run. The `hooks` task in
`templates/mise.toml` stops when the project sets `core.hooksPath`.

## How a consuming project learns of this

- `.changelog/` holds one file for each change that asks a project to act. The file lists the
  action. The installer's drift report lists each new file after a submodule bump. See
  [.changelog/README.md](../../.changelog/README.md).
- `hooks/check-wiring.sh` prints one note at session start in a project with no `hk.pkl`. The
  note never fails `--ci`.

## Gotchas

| Symptom | Cause and fix |
|---|---|
| `mise run hooks` asks to trust the config | `mise.toml` holds tasks. Run `mise trust` once |
| `mise run hooks` stops and names `core.hooksPath` | Another tool owns the hooks. Unset it, or merge by hand |
| A pre-push test needs a tool you lack | Run `mise install` |
| A new worktree has no hooks | It does. Worktrees share the hooks. Run `hk install` only once |
