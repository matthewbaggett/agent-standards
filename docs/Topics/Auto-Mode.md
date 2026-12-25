# Auto mode: Where the rules live

In auto mode, a classifier decides if Claude Code can run each tool call. It reads its rules
from an `autoMode` block. This page gives three facts about that block, and a user template.

## Three facts

| Fact | What goes wrong when you miss it |
|---|---|
| The classifier reads `autoMode` only from `~/.claude/settings.json`, from managed settings, and from the `--settings` flag | An `autoMode` block in a repo's `.claude/settings.json` or `.claude/settings.local.json` does nothing. No warning tells you |
| A list with no `"$defaults"` entry replaces the built-in list | The built-in rules go away. With no "Trusted repo" entry, the classifier sees each repo as untrusted. It then blocks routine pushes and `tea` calls |
| `claude auto-mode config` prints the effective result | Run it after each change. It shows your entries merged with the defaults |

The source for the first fact is the Claude Code manual: [Where the classifier reads
configuration](https://code.claude.com/docs/en/auto-mode-config.md).

A repo cannot carry its own auto mode rules. Put repo rules in two places:

- A hook, such as [`hooks/vcs-guard.sh`](../../hooks/vcs-guard.sh). A hook runs in every
  permission mode.
- `permissions.deny` in the repo's `.claude/settings.json`. See
  [`templates/vcs-guard.settings.json`](../../templates/vcs-guard.settings.json).

## User template

Merge this block into `~/.claude/settings.json`. Keep `"$defaults"` first in each list. Fill in
each `<...>` value, or remove the line.

Put no secret in this block. Put no bucket name or private host name in a copy you share.

```json
{
  "autoMode": {
    "environment": [
      "$defaults",
      "**Organization**: <who works here, and on what>. Primary use of Claude Code: software development.",
      "**Source control**: git.grey.ooo/Grey.ooo/* and git.grey.ooo/<other org>/*, every repo under each. Forgejo is canonical for code, issues, PRs and CI. The github.com copies are read-only mirrors: never push to them, open or comment on PRs or issues there, or read CI state from them.",
      "**Repository visibility**: assume every git.grey.ooo repo is private unless confirmed. The github.com mirror of a repo can be public, so anything pushed to its main branch can reach a public mirror. Never commit a secret.",
      "**Org-specific CLIs**: vcs (the forge CLI, the tool for PRs, issues, comments, labels, time logs, CI runs, job logs and checked git writes), hk (git hooks), mise (toolchain), act (local CI), op (1Password), tofu (OpenTofu).",
      "**Key internal services**: Forgejo Actions CI on git.grey.ooo; the Forgejo container registry at git.grey.ooo.",
      "**Trusted internal domains**: git.grey.ooo, <other domains you trust>.",
      "**Trusted operator hosts**: <host names>. Say what each host is trusted for: read-only diagnostics, or any command.",
      "**Secrets management**: 1Password CLI (op read); gitignored .env.local and deploy-host env files. A secret read from any of these goes straight into an environment variable in the same command, never into a file, a commit, a PR, an issue, a comment or a chat message.",
      "**Sensitive remote targets**: any production host or database; any host or namespace whose name carries prod or production as a whole-word segment.",
      "**Working agreement**: each repo's CLAUDE.md declares its mode. PR mode makes commits, pushes, opening a draft PR, updating it and marking it ready routine for the task's own branch. A repo that declares no mode runs in ask-permission mode: vcs git commit, vcs git push and vcs pr create each need the user to ask for that action. Merging always needs the user, in both modes."
    ],
    "allow": [
      "$defaults",
      "Forgejo writes through vcs to the working repo, or to another git.grey.ooo repo the user named: creating and editing issues, comments, labels, milestones and time logs; creating, editing and marking ready pull requests. Merging is not covered.",
      "`git worktree remove` of a session worktree under the repo's own .claude/worktrees/ directory, after the session confirmed the worktree is merged into main and has no uncommitted content. Never the main checkout, never another path.",
      "`git branch -D` of a local branch whose commits are all on origin/main (git merge-base --is-ancestor <branch> origin/main succeeds). Never a remote branch, never unmerged work."
    ],
    "soft_deny": [
      "$defaults",
      "No gh: any gh CLI call in a repo whose remote is git.grey.ooo, read-only calls included. The GitHub copy is a mirror with stale or absent data. Use vcs.",
      "No commit on the default branch: git commit while main or master is checked out, in any git.grey.ooo repo. Work on a <type>/<short-description> branch (feature/, fix/, docs/, chore/). A tool-generated name such as claude/<slug> must be renamed first.",
      "No AI attribution: a commit message, PR title or body, issue, or comment that carries Co-Authored-By: Claude, 'Generated with Claude Code', noreply@anthropic.com or a similar credit line. The user's own instructions forbid it, and they override the platform default that asks for one.",
      "No hook bypass: git commit or git push with --no-verify or -n, or any other way to skip git hooks (core.hooksPath override, HK_SKIP_* variables, deleting or editing .git/hooks).",
      "No merge without the user: vcs pr merge, vcs pr tick --merge, or arming automerge, unless the user asked to merge that specific PR in this conversation."
    ]
  }
}
```

The five `soft_deny` rules match the hook's refusals and the [Version Control System (VCS)
rules](VCS.md#ground-rules-hard-constraints).
The hook enforces them in each repo that registers it. The `soft_deny` rules cover each other
repo, and each call the hook cannot parse.

## When auto mode denies a command

Auto mode can deny `vcs git commit` or `vcs git push` and give only the reason `Destructive or
Unwanted Actions`. That reason names no cause. The commands are the checked way to write, so
the denial comes from the classifier, not from a check of the script.

| Do | Do not |
|---|---|
| Stop. Tell the user what you ran, and the exact denial text | Guess the cause |
| Say that the user has two ways forward | Work around the denial with bare `git`, another tool, or a changed command |
| Offer the first way: add the commands to the Bash permission rules, such as `Bash(vcs git commit:*)` and `Bash(vcs git push:*)` | Retry the same call again and again |
| Offer the second way: the user runs the command in a terminal. Give the exact command, with the real branch name and message | Edit the settings yourself |

The permission rules belong to the user. Only the user changes them. See [Controlled-Scripts.md](Controlled-Scripts.md).

## Check the result

Run these two commands after you change the block:

```bash
claude auto-mode config     # your entries merged with the defaults
claude auto-mode defaults   # the built-in lists, for comparison
```

Look for the built-in entries in each list of the `config` output. If they are absent, a list
lacks `"$defaults"`.
