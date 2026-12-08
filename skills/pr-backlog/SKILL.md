---
name: pr-backlog
description: Review the open pull requests of this repo with the user. Builds owner-labelled tables, lists PRs awaiting review apart from work to do, checks which are redundant or stale, and agrees with the user which of their own PRs to work. Use when the user asks to review, triage, or select from the PR backlog, or before starting a dev-session lead.
argument-hint: "[own|all]  optional: own (default) shows only the PRs of the user. all adds a table for other authors"
allowed-tools: Bash(vcs pr list*), Bash(vcs pr status*), Bash(git fetch*), Bash(git diff*), Bash(git log*), Bash(git grep*), Bash(git merge-base*), Read, Grep, AskUserQuestion
---

# Pull request backlog review

Read-only. Change nothing on any PR. A commit, a push, and a PR comment need the user's go-ahead.

## Steps

1. **List.** Run `vcs pr list`. Run `vcs pr status <n>` for each PR you need to describe: its
   state, draft flag, mergeable word, conflicted files, and CI word. Run `git fetch origin` first.
2. **Name the owner.** Map the tracker login to a person. Use the memory notes if they hold the
   mapping. When a login has no mapping, show the login and ask the user. A bot login (Renovate,
   Dependabot) is its own owner.
3. **Describe, never only number.** Each row says what the PR changes in one clause. Take it from
   the title and the first lines of the body. The user can't review from numbers.
4. **Check redundancy.** For each PR of the user, compare its diff with `origin/main`:
   `git diff origin/main...<head>`, then `git grep` the changed lines on `origin/main`. A PR whose
   change is already on `main` is redundant. Say so, with the evidence: the commit or PR that
   landed it.
5. **Check state.** Read the state from `vcs pr status`:

   | State | Meaning |
   |---|---|
   | Conflicted | The PR conflicts with its base |
   | Red | A check fails |
   | Pending | A check still runs |
   | Green, no review | Checks pass, no approving review. The PR awaits review |
   | Green, mergeable | Ready |

   Note stacked PRs: the base isn't `main`.
6. **Split off the awaiting-review PRs.** A PR of the user awaits review when all three hold: it
   isn't a draft, no check fails or runs, and it lacks only a review. It needs a reviewer, not work.
   Never list it as work to do. Put it on the "Awaiting review" list, not in the tables.
7. **Group the tables.** Show only the user's own PRs, unless the argument is `all`. Leave every
   other person's PR out of the tables otherwise.
   - Workable: a draft, a conflict, a red check, or a stale PR.
   - To drop: a redundant PR.

   Every table has an **Owner** column. Columns: PR, Owner, What it does, Size, State.

   **Link every PR.** The PR cell is a Markdown link with the title and the full web address,
   never a bare number: `[#343 Heal vendor/ in the vendor check](https://git.grey.ooo/Grey.ooo/<repo>/pulls/343)`.
   Keep the link when you mention a PR outside a table.

   **Awaiting review list.** One line for each PR, after the tables:

   ```text
   [#343 Heal vendor/ in the vendor check](<web address>), <short description>
   ```

   The description is 5 to 8 words, or the PR title when it's that short. No full stop. When the
   PR names an issue, add the issue as a link before the PR link.
8. **Ask the user** which workable PRs the lead takes. Use `AskUserQuestion` with a recap of the
   decision. Offer only the user's own PRs, and never the awaiting-review ones.

## Rules

- Work only on the user's own branches. Another person's PR stays out of the tables and is never
  edited.
- "Drop" means remove from the list. Close a PR only when the user says to close it.
- Say what you verified and what you didn't.
- Write any text for a commit or a PR in ASD-STE100.
- Never use `gh`. Read with `vcs`. See [the version control reference](../../docs/Topics/VCS.md).
