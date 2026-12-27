---
name: latest-latest
description: Bring a project to the newest main and the newest agent-standards, then prove the install is whole. It fast-forwards main, moves the submodule pin forward, adds each missing tool pin, runs the installer, and checks the wiring in CI mode. Then it commits the bump on a branch and opens the pull request. Use when the user asks for the latest main on the latest agent-standards, for a standards pin bump, or for proof that the standards are fully installed.
argument-hint: "[check]"
allowed-tools: Bash(git *), Bash(mise *), Bash(make *), Bash(.claude/agent-standards/bin/install.sh*), Bash(.claude/agent-standards/hooks/*), Bash(.claude/check-wiring.sh*), Bash(bin/*), Bash(tools/forgejo/*), Read, Edit, Write, Grep, Glob
---

# Latest-latest

`/self-check` tells a user which part of the wiring fails. This skill makes it whole. The two
cover different jobs:

| Skill | Job |
|---|---|
| `/self-check` | Reads the wiring and judges each part. It changes nothing without a yes |
| `/latest-latest` | Moves the project to the newest main and the newest pin, then installs and proves it |

Run this in the project's **main checkout**, not in a worktree. A worktree shares the submodule
of its parent, so a pin move there confuses the parent.

With the argument `check`, run the reads only: step 1, the counts and the ancestor test of step
3, and step 6. Report, and change nothing. Use that mode to answer "how far behind is this
project?"

## Step 1: Read the state before you change it

Run these reads. Print a table of the four facts.

```bash
git status --short
git branch --show-current
git fetch origin --prune
git rev-list --left-right --count main...origin/main
git submodule status .claude/agent-standards
```

| Fact | What it means |
|---|---|
| A dirty tree | Stop. Name each file. Ask the user what to keep. `/all-good` sorts them |
| A branch that is not main | Stop. Ask the user. This skill moves main, so it needs main |
| The counts from `rev-list` | The left number is ahead. The right number is behind |
| A `-` in front of the submodule hash | The submodule never checked out. `git submodule update --init --recursive` fixes it |

An untracked file that belongs to the user, such as an editor config, does not block the run.
Name it, and leave it alone.

## Step 2: Fast-forward main

```bash
vcs git pull
```

**Do not use `vcs git merge` here.** It refuses a merge that lands on main, by design.
`vcs git pull` only moves the branch forward and writes no commit, main included.

A non-zero exit means local main holds a commit that origin does not. Stop, and name that commit.

## Step 3: Move the pin forward

First sync the submodule to the pin that the new main carries. Then read how far that pin sits
behind its own main.

```bash
git submodule update --init --recursive
git -C .claude/agent-standards fetch origin --prune
git -C .claude/agent-standards rev-list --left-right --count HEAD...origin/main
```

**Prove the move is forward before you make it.** A pin that goes back un-ships every standards
change between the two, and no merge conflict warns you:

```bash
git -C .claude/agent-standards merge-base --is-ancestor HEAD origin/main
```

| Exit | Verdict | Do |
|---|---|---|
| 0 | Forward | Move the pin. `git -C .claude/agent-standards checkout --detach origin/main` |
| 1 | Not an ancestor | Stop. The two trees diverged. The user decides which tree ships |

Then run `git submodule update --init --recursive` again, for the submodules of the submodule.

A pin that already matches `origin/main` needs no move. Say so, and carry on to step 4. The
install can still be stale.

## Step 4: Match the tool pins

The checked git commands (`vcs git commit`, `vcs git push`) and the tracker commands
(`vcs pr`, `vcs issue`) all run in the `vcs` binary. Without the binary, each one fails. Then no
commit, no push, and no pull request works.

```bash
grep -n "matthewbaggett/vcs" mise.toml .claude/agent-standards/mise.toml
```

The canonical pin lives in `.claude/agent-standards/mise.toml`. Copy its `vcs` line into the
project's own `mise.toml` with the file tools, at the version that the submodule names. Bring
`hk` and `pkl` up to the versions of `templates/mise.toml` in the same edit. Keep each pin the
project added for itself, such as `vale` or `jq`.

```bash
mise install
mise which vcs
```

`templates/mise.toml` does not carry the `vcs` line yet. Read the submodule's own `mise.toml` for
the version, never the template.

**Run `vcs` from the `PATH`.** A non-interactive shell often
does not activate mise, so `command -v vcs` finds nothing even after a good install. Then run
the path from `mise which vcs` in place of `vcs`. Never change `PATH` in the same
command as a `vcs` call. The guard refuses that, because a changed `PATH` could swap in a fake
linter.

## Step 5: Run the installer

```bash
.claude/agent-standards/bin/install.sh
```

It links each new script, skill, and command, refreshes `.claude/check-wiring.sh`, merges the
new settings fragments, copies the wiring workflow, and writes the stamp. State each line it
prints.

The installer also reports a missing `pre-commit` or `pre-push` git hook. **Do not install
those.** A git hook is a standing change for every worktree, so it is the user's call. Report the
fix line and move on.

## Step 6: Prove the wiring

```bash
.claude/check-wiring.sh --ci; echo "exit=$?"
```

Exit 0 is the proof. Exit 1 prints each fault. Fix each one, then run it again. Never report the
install as whole on any other exit code.

In `check` mode, stop at this step. Report the result.

## Step 7: Read what changed

The wiring check prints each file that moved between the old pin and the new one. Read the
entries that change how a session must work:

| Entry | Why it matters |
|---|---|
| `CLAUDE.md` | A new rule, or a changed one. Read the diff |
| `hooks/*` | A new guard can refuse a call that worked yesterday |
| `skills/*`, `commands/*` | A new skill. Name each one in the report |
| `tools/forgejo/*` | A changed script interface, such as the move to the `vcs` binary |

Name each new skill and each new guard in the final report. The user gets no other notice of
them.

## Step 8: Commit the bump and open the pull request

The commit holds the gitlink, the stamp, `settings.json`, the fresh `check-wiring.sh`, each new
link, the new workflow, and `mise.toml`. Leave the user's own untracked files out.

```bash
vcs git branch create chore/bump-agent-standards-<short-sha>
```

Use the new pin's short sha in the branch name. A plain `chore/bump-agent-standards` often
exists already, from an earlier bump whose branch stayed behind.

Commit and push with `vcs git commit` and `vcs git push`. Run the commit as its own call.
A direct `vcs git commit` skips the staged-Markdown prose lint of the old `vcs-commit.sh`. The hk
pre-commit `prose` step covers that lint.
Write the message to a file, and pass it with `-F`. Then open the pull request with
`vcs pr create`.

**Permission follows the project's working agreement mode.** Ask-permission mode asks before the
commit and before the push. Pull request mode runs both. Opening the pull request never asks, in
either mode. See [`VCS.md`](../../docs/Topics/VCS.md#working-agreement-mode).

A pin bump pull request takes automerge, with no ask. Forgejo arms automerge in the web page
only. So merge it directly when it is already green and mergeable. See
[`VCS.md`](../../docs/Topics/VCS.md#pull-requests).

Hand the pull request to the PR patrol. With no patrol, watch it to green with `vcs pr watch
<n>`. See [Hand it to the patrol](../../docs/Topics/VCS.md#hand-it-to-the-patrol-then-archive).

## The traps

Each row below cost a real session time. Read them before you start.

| Trap | What happens | The way through |
|---|---|---|
| `vcs git merge` on main | It refuses, and the refusal looks like a bug | Use `vcs git pull` for main |
| A stale branch name | `vcs git branch create` fails with `already exists` | Put the new pin's short sha in the name |
| The `vcs` binary | Each write command fails | Pin it in `mise.toml`, then run the path from `mise which vcs` |
| The prose lint on the title | It reports a readability grade, not a word | Make the title shorter and plainer. Drop the hash and the tool name |
| The word `hook` in a message | The lexicon check calls it profane | Write `guard`, `script`, or `check` |
| A contraction in a message | The lint bans contractions | Write each word out in full in the message and the body |
| The pin that goes back | No conflict, and three standards changes un-ship | Prove it with `merge-base --is-ancestor`, each time |

## Step 9: Report

Report a table with one row for each step: the state before, the state after, and the verdict.
Name the old pin and the new pin by short sha. Name each new skill and each new guard. Name each
thing you left for the user, such as the git hooks, or a branch protection rule.

## What this skill never does

| Not this | Why |
|---|---|
| Install the git hooks | A standing change for every worktree. The user's call |
| Change branch protection | A repository setting. The owner's call |
| Merge a pull request | Only a user grant, or the automerge rule for a pin bump, merges one |
| Move a pin back | The user decides which tree ships |
| Touch an untracked file of the user's | It is not part of the bump |
