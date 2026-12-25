# The vcs binary

`vcs` is one Go command for Forgejo, Gitea, and GitHub. Run it as `vcs <noun> <verb> [args]`.
It replaces the `vcs-*.sh` and `forgejo-*.sh` scripts of `tools/forgejo/`. The project removed
those scripts. It kept six that have no binary verb yet. See [Forgejo-Scripts.md](Forgejo-Scripts.md).

## Where it lives

| What | Where |
|---|---|
| Source repository, canonical | <https://git.grey.ooo/packages/vcs> |
| Releases, and the files mise installs | <https://github.com/matthewbaggett/vcs/releases> |
| Latest release | <https://github.com/matthewbaggett/vcs/releases/latest> |
| Local checkout on Matt's machine | `~/Projects/Grey.ooo/vcs` |

Forgejo is canonical. GitHub holds the release files. The mise `github:` source reads them.
Each release holds six bare binaries and one checksum file.

## Every project gets it through mise and hk

Every project that imports agent-standards installs `vcs` with mise. hk then runs the checks that
a bare `vcs git commit` does not run. A session never installs a hook. The user opts in. See
[Git hooks with hk and mise](Git-Hooks-hk.md).

| Step | What to do |
|---|---|
| 1 | Merge [templates/mise.toml](../../templates/mise.toml) into the project's `mise.toml`. It pins `vcs`. |
| 2 | Copy [templates/hk.pkl](../../templates/hk.pkl) to the project root. It runs the staged-Markdown prose lint at `pre-commit`. |
| 3 | Run `mise install`. Then run `mise run hooks`. |
| 4 | Check with `vcs --version`. |

The pin in `mise.toml` is exact:

```toml
"github:matthewbaggett/vcs" = { version = "0.0.18", rename_exe = "vcs" }
```

The release files are bare binaries, so `rename_exe` names the command `vcs`. Pin the version.
mise hides a release that is newer than its release-age filter, so `latest` can find nothing on
a fresh release. Renovate raises the pull request that moves the pin.

## What a session does when `vcs` is missing

A `SessionStart` hook, [`hooks/vcs-awareness.sh`](../../hooks/vcs-awareness.sh), runs in every
session. It puts the rule in the session's context before the first tool call.

| State | What the hook prints |
|---|---|
| `vcs` on `PATH` | The version, the verb table, and the rules: no bare git write, no `gh`, no `tea` or `fj` write |
| mise has `vcs`, the shell does not activate mise | Run `mise exec -- vcs`. Ask the user to activate mise in the shell profile |
| `mise.toml` pins `vcs`, nothing installed | Run `mise install`. Ask before `mise run hooks` |
| `mise.toml` has no pin | Merge [templates/mise.toml](../../templates/mise.toml), add the `vcs-installed` hk step, then `mise install`. Make the change on a branch |
| mise is missing | Tell the user. Never install mise without the user's approval |

### The self-test

When `vcs` is on `PATH`, the hook also runs a self-test. It reads local state only and makes no
network call. It prints `VCS SELF-TEST: <n> ok, <m> to fix.` and one line for each check. A line
starts with `[ok]` or `[FIX]`. A `[FIX]` line holds the step to take. The session runs each safe
step itself and asks the user for the rest. It says in its first reply what failed.

| Check | A `[FIX]` means | The step |
|---|---|---|
| The binary runs | `vcs git branch list` failed | `mise install`, then `mise exec -- vcs git branch list` |
| The version matches the pin | The installed version differs from `mise.toml`, or the pin is missing | `mise install`. A copy of `vcs` outside mise that comes first on `PATH` hides the pinned one. Ask the user to remove it |
| The pin is new enough | The project pins an older `vcs` than the `mise.toml` of agent-standards | Move the pin on a branch, then `mise install` |
| The `vale` verb exists | `hk.pkl` runs `vcs vale`, and this `vcs` has no such verb | `mise install` |
| hk and the git hooks | No `hk.pkl`, no `vcs-installed` step, no `hk` on `PATH`, `core.hooksPath` has a value, or no pre-commit hook | Copy [templates/hk.pkl](../../templates/hk.pkl). Ask the user, then run `mise run hooks` |
| A forge sign-in exists | Neither `VCS_TOKEN` nor a `tea` login is present | The user sets `VCS_TOKEN` or runs `tea login add`. Never paste a token into chat |

A session with no `vcs` does read-only work: `git status`, `log`, `diff`, `show`, `fetch`. It
never falls back to a bare `git commit`, `git push`, `gh`, or `curl`. The `vcs-guard` hook refuses
those calls in every permission mode. The off switch of the awareness note is `VCS_AWARENESS=off`.
`bin/install.sh` links the hook and registers it. See
[templates/vcs-awareness.settings.json](../../templates/vcs-awareness.settings.json).

## Run it directly

| Task | Command |
|---|---|
| Commit, push, branch, merge, rebase | `vcs git commit`, `vcs git push`, `vcs git branch`, `vcs git merge`, `vcs git rebase` |
| Open, edit, ready, close, or merge a pull request | `vcs pr create`, `vcs pr edit`, `vcs pr ready`, `vcs pr close`, `vcs pr merge` |
| Read a pull request, list them, find the one of a branch | `vcs pr status`, `vcs pr list`, `vcs pr bind` |
| Watch a pull request until CI ends | `vcs pr watch <index>` |
| Comment on an issue or a pull request | `vcs comment add` |
| Create, list, view, or edit an issue | `vcs issue create`, `vcs issue list`, `vcs issue view`, `vcs issue edit` |
| Read CI runs, jobs, logs, and red jobs | `vcs ci runs`, `vcs ci jobs`, `vcs ci log`, `vcs ci failed` |

The binary reads `$VCS_TOKEN`, then the `tea` login of the host. It checks each text it sends
before it sends the text. A finding exits 65.

`vcs git commit` lints the message. It does not lint the staged Markdown. The `prose` step of the
hk `pre-commit` hook does, so install hk. The `scripts/vcs-checks.sh` project check stands in
until the binary lints the staged Markdown itself.

## Removed scripts

The project removed the scripts below. It added no shim and no compat mode. Run the command in the
right column. The guard hook still refuses a call to an old name.

| Removed script | Command |
|---|---|
| `vcs-commit.sh`, `vcs-push.sh`, `vcs-branch.sh`, `vcs-merge.sh`, `vcs-rebase.sh` | `vcs git commit\|push\|branch\|merge\|rebase` |
| `vcs-pr.sh` | `vcs pr create\|edit\|ready\|draft\|close\|merge\|rebase`, and `vcs comment add` for `comment` |
| `vcs-issue.sh` | `vcs issue create\|edit`, and `vcs comment add` for `comment`. Labels: `vcs issue edit --add-label --rm-label` |
| `vcs-comment.sh` | `vcs comment list\|add\|edit\|delete` |
| `vcs-label.sh`, `vcs-milestone.sh`, `vcs-time.sh` | `vcs label`, `vcs milestone`, `vcs time` |
| `vcs-pr-status.sh`, `vcs-pr-list.sh`, `vcs-pr-bind.sh` | `vcs pr status`, `vcs pr list`, `vcs pr bind` |
| `vcs-statuses.sh` | `vcs pr statuses <sha>` |
| `vcs-issue-list.sh`, `vcs-issue-new.sh`, `vcs-issue-view.sh`, `vcs-issue-timeline.sh` | `vcs issue list\|newer\|view\|timeline` |
| `vcs-ci-runs.sh`, `vcs-ci-jobs.sh`, `vcs-ci-log.sh`, `vcs-ci-failed.sh` | `vcs ci runs\|jobs\|log\|failed` |
| `vcs-package.sh`, `vcs-secret.sh`, `vcs-workflow.sh` | `vcs package`, `vcs secret`, `vcs workflow dispatch` |
| `vcs-protection.sh`, `vcs-runners.sh`, `vcs-stopwatch.sh` | `vcs protection list`, `vcs runners list`, `vcs stopwatch list` |
| `watch-pr.sh` | `vcs pr watch` |
| Every `forgejo-*.sh` name | The command of the matching `vcs-*.sh` row |

Six scripts stay until the binary owns their verbs: `vcs-board.sh`, `vcs-session.sh`,
`vcs-attach.sh`, `vcs-heal-label.sh`, `vcs-tick-merge.sh`, and `vcs-feedback.sh`. Each one
prints one deprecation line. `vcs-attach.sh`, `vcs-heal-label.sh`, `vcs-tick-merge.sh`, and
`vcs-feedback.sh` hand their whole job to the binary. See
[Forgejo-Scripts.md](Forgejo-Scripts.md#scripts-that-stay).
