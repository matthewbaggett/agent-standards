# Version control digest

A short form of [VCS.md](VCS.md) (111 KB). A project imports this page, not `VCS.md`, because an
import loads on every turn of every session. Read the full section of `VCS.md` at the point of
action. See [Token-Savings.md](Token-Savings.md).

## Rules that apply every turn

- Name the branch `type/short-description`. Types: feature, fix, docs, chore, refactor, test,
  ci, perf, build, revert. Never commit to `main`.
- Add no AI credit line to a commit message or a pull request body.
- Use the `vcs` binary: `vcs git commit`, `vcs git push`, `vcs git branch`, `vcs git merge`,
  `vcs git rebase`, `vcs pr`, `vcs issue`, `vcs comment`. Never use
  bare `git` writes, and never use `gh`. `git status`, `log`, `diff`, `show` and `fetch` stay open.
- Run `vcs git commit` as its own Bash call. Read its whole result before the next step.
- Commit and push permission follows the working agreement mode of the project `CLAUDE.md`.
  Ask-permission mode (the default) asks first. Pull request mode commits, pushes and opens the
  draft pull request without a new ask.
- You may always file an issue and open a pull request. A merge keeps its own rule.
- Never commit a secret. Never ask the user to paste a secret into chat.
- One piece of work has one pull request. When the code comes soon, open no docs-only pull
  request. When a design pull request exists, put the code on it, and set it back to draft if
  it was ready. Rewrite the title, description and document status as the code arrives. See
  [A design travels with its code](VCS.md#a-design-travels-with-its-code-no-separate-docs-only-pull-request).

## Where to read the full rule

| When you | Read in the full page |
|---|---|
| Choose ask-permission or pull request mode | [Working agreement mode](VCS.md#working-agreement-mode) |
| Commit | [Before you commit](VCS.md#before-you-commit), [Run the commit alone](VCS.md#run-the-commit-alone-read-its-whole-result-first), [Commit messages](VCS.md#commit-messages) |
| Name or rename a branch | [Branching](VCS.md#branching) |
| Open or update a pull request | [Pull requests](VCS.md#pull-requests) |
| Wait on CI | [Watch it with the script](VCS.md#watch-it-with-the-script), [Link the run while you wait](VCS.md#link-the-run-while-you-wait) |
| Fix a conflict | [Fix your own conflicts](VCS.md#fix-your-own-conflicts-proactively-not-when-someone-points-at-them) |
| Hold work in progress | [Work in progress](VCS.md#work-in-progress-commit-early-draft-early-ready-on-completion) |
| Park or block a pull request | [Parked or blocked](VCS.md#parked-or-blocked-a-draft-a-comment-and-a-label) |
| Claim an issue | [Claiming work in flight](VCS.md#claiming-work-in-flight) |
| Log time | [Tracking time](VCS.md#tracking-time) |
| Find the `vcs` command for a task | [`vcs` first](VCS.md#vcs-first-the-command-for-each-task) |
