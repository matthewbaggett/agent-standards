# Controlled-access scripts: One checked way to write

An agent doesn't run a write command of `git` or a write call to the tracker by hand. It runs a
script. The script runs its checks, stops at the first failure, and prints the full result.
This page lists every such script. Issue
[#364](https://git.grey.ooo/Grey.ooo/agent-standards/issues/364) (Make agents use checked
scripts, not bare git) made the rule. Issue
[#363](https://git.grey.ooo/Grey.ooo/agent-standards/issues/363) (Run git commit alone, and
read each result before the next step) folded into it.

## Run `vcs` directly

Agents run `vcs git commit`, `vcs git push`, `vcs git branch`, `vcs git merge`, and
`vcs git rebase`. The project removed the `vcs-commit.sh` family of scripts. It added no shim.
See [Vcs-Binary.md](Vcs-Binary.md). A direct `vcs git commit` doesn't lint the staged Markdown.
The `prose` step of the hk pre-commit hook (`hk.pkl`) covers it.

## Names

The `vcs` binary works on a Forgejo remote and on a GitHub remote. The six scripts that stay in
`tools/forgejo/` have a `vcs-` name. See [Forgejo-Scripts.md](Forgejo-Scripts.md#scripts-that-stay).

## What a failure tells you

Each script that stops on a failed check also names the next step. A stop is never a bare
refusal. The text ends with the command that repairs the cause, or the command that re-runs the
check alone.

| Failure | The text names |
|---|---|
| The prose lint finds a problem | One fix hint for each kind of finding, the word swaps page, and a command that checks new wording alone, with no commit and no send |
| A body, a title, or a comment fails the lint | The body file to edit, and the command that lints that file alone. The script sends nothing until the lint passes |
| An AI-attribution line | The line to delete, and a note that the project rule beats the platform default |
| A skipped hook (`--no-verify`, `-n`) | `git hook run pre-commit`, to run the hook alone |
| The wiring check fails | The installer that repairs it, and the check command that re-runs it alone |
| The project check fails | `./scripts/vcs-checks.sh <phase>`, to re-run only that check |
| The branch name is wrong | The `<type>/<short-description>` shape, with an example |
| The linter is missing | The command that restores it from the agent-standards checkout |

The fix hints of the prose lint come from `tools/vale/lint-prose.sh`, so a commit, a merge, a
pull request, an issue, and a comment all print the same ones. A new kind of failure in a
script adds its next step in the same change.

## How the scripts find the host

The git scripts read the address of the `origin` remote. A `github.com` address means GitHub.
Any other address means Forgejo. There is no setting. The host changes only the text that the
script prints, such as the web address that opens a pull request.

## The checked git commands

Each command takes the arguments of the git command it replaces. A leading `-C <dir>` works as
it does for `git`. Each one prints one line for each check, then the full output of git. It
exits with the exit code of git. Run each one as its own Bash call, and read the whole result
before the next step. See the [commit rule](VCS.md#run-the-commit-alone-read-its-whole-result-first).

| Command | Replaces | Checks, in order |
|---|---|---|
| `vcs git commit` | `git commit` | No `--no-verify` and no `-n`. The branch isn't `main` or `master`. The branch name passes `scripts/lint-branch-name.sh`. The message has no AI-attribution line. The message passes the prose lint. The wiring holds. `scripts/vcs-checks.sh commit` passes |
| `vcs git push` | `git push` | No force-push of any form. No `--no-verify`. The wiring holds. `scripts/vcs-checks.sh push` passes. With no arguments it adds `-u origin <branch>` when the branch has no upstream. It prints how to open the pull request on the host |
| `vcs git branch` | `git branch`, `git switch -c`, `git checkout -b` | `create` and `rename` check the name with `scripts/lint-branch-name.sh`. `rename <new>` with one argument renames the current branch. A commit refused on a bad name prints this fix. `rename` also refuses the default branch. `rename --remote` renames the branch on `origin`. On a Forgejo host it uses the rename call, so an open pull request keeps its number. On another host it pushes the new name and deletes the old name, and the host closes a pull request on the old name. `delete` refuses the current branch and the default branch. `delete --force` runs `git branch -D`. `delete --remote` also deletes the branch on `origin` |
| `vcs git merge` | `git merge` | No `--no-verify`. The branch isn't `main` or `master`. The message passes the same checks as a commit message. The wiring holds, or the merge of main fixes it. A check that fails before a clean merge runs again on the result. The branch goes back when it still fails. `scripts/vcs-checks.sh merge` passes. `--abort` and `--quit` skip the checks. `--continue` runs only the wiring check |
| `vcs git rebase` | `git rebase` | No `--no-verify` and no interactive flag. The branch isn't `main` or `master`. `origin` doesn't hold the branch, because a rebase of a pushed branch needs a force-push. The wiring holds. `scripts/vcs-checks.sh rebase` passes. `--abort`, `--continue`, `--skip`, and `--quit` skip the checks |

The read-only commands stay open to bare use: `git status`, `git log`, `git diff`, `git show`,
`git fetch`, and a `git branch` that only lists.

### What a project names

When the project has no file for a check, the command skips that check. The skip prints a line,
so nobody reads a skipped check as a passed one.

| File | Used for |
|---|---|
| `scripts/lint-branch-name.sh` | The branch name check. It gets the name and exits 0 or 1 |
| `.vale.ini` and `vale` | The prose lint of a message. The scripts call `tools/vale/lint-prose.sh` |
| `hooks/check-wiring.sh`, or `.claude/agent-standards/hooks/check-wiring.sh` | The wiring check. `AGENT_STANDARDS_WIRING_GUARD=off` skips it on purpose |
| `scripts/vcs-checks.sh` | The checks that only the project knows, such as ShellCheck and a lint of the staged files. The script gets the phase (`commit`, `push`, `merge`, or `rebase`) as its one argument. A non-zero exit stops the script |

## The tracker write commands

Each `vcs` command lints every title, body, comment, and description before it sends anything.
It sends nothing when the lint finds a fault, and it exits 65. See
[Forgejo-Scripts.md](Forgejo-Scripts.md#text-you-send). The read commands send no text, so they
have no lint. The [command table](Vcs-Binary.md#run-it-directly) lists both. The scripts that
stay, `vcs-board.sh`, `vcs-session.sh`, `vcs-attach.sh`, `vcs-heal-label.sh`,
`vcs-tick-merge.sh`, and `vcs-feedback.sh`, are in [Forgejo-Scripts.md](Forgejo-Scripts.md#scripts-that-stay).

## How a project wires it

Run `.claude/agent-standards/bin/install.sh` and commit `.claude/` with the submodule bump. The
installer does four things for this page:

1. It links each script that stays into the project's `bin/`. The lib `vcs-lib.sh` stays in the
   submodule.
2. It merges the deny entries of `templates/vcs-guard.settings.json` into
   `.claude/settings.json`. They stop a bare `git commit`, `git push`, `git merge`,
   `git rebase`, and the write forms of `git branch`, `git switch -c`, and `git checkout -b`. The
   installer adds no `permissions.allow` entry and removes none. A call of a script still goes through the
   normal permission prompt, so the ask-permission mode of the project holds.
3. It registers `hooks/vcs-guard.sh`. The hook refuses a bare write command of `git` too, in every
   permission mode, and names the `vcs git` command to use. It also refuses a `git commit` or a
   `vcs git commit` call that shares a command with another step.
4. It records the submodule commit in the stamp.

`AGENT_STANDARDS_BARE_GIT=allow` in the `env` block of the settings turns the hook refusal of a
bare write command off. Use it only for a project that can't run `vcs` yet. The
permission deny entries stay.

## Add a controlled script

| Step | Do this |
|---|---|
| Home | Add the verb to the `vcs` binary at <https://git.grey.ooo/packages/vcs>. Add a script here only as a stopgap, with a `vcs-` name and no host in it |
| Checks | Run each check in order. Stop at the first failure. Print one line for each check |
| Result | Print the full output of the command it wraps. Exit with that exit code |
| Test | Add `<name>.test.sh` beside it. Add the test to `.github/workflows/ci.yml` |
| Wire it | Add the script to `BINS` in `bin/install.sh`. Add a deny entry to `templates/vcs-guard.settings.json` when it replaces a command |
| List it | Add a row to this page and to the table of the README |
