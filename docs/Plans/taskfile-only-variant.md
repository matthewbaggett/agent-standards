# Plan variant: The Task runner only

This page compares two ways to remove the loose scripts of this repo. Plan A is one compiled Go
program. See [forgejo-go-app.md](forgejo-go-app.md) and
[pull request 277](https://git.grey.ooo/Grey.ooo/agent-standards/pulls/277). This page is Plan B.
Plan B uses the Task runner (go-task, taskfile.dev) and nothing else. It builds no program of
its own. It keeps no loose script at the end.

A slice of Plan B lives on branch `feature/taskfile-only`. The slice is big enough
for a fair comparison. This page says what the slice does, what it measured, and what broke.

## Verdict in short

Plan B works for the slice. It's smaller to ship than Plan A. It's weaker to maintain than Plan
A. The Task shell isn't Bash, and that costs the most. Read the
[recommendation](#recommendation) for the choice.

## What the slice holds

| Area | Where | Lines | What it holds |
|---|---|---|---|
| Shared code | `taskfiles/lib.yml` | 281 | Exit codes, host detection, the write scope rule, the transport, paging, the prose lint |
| forge | `taskfiles/forge.yml` | 341 | `pr-status`, `pr-list`, `pr` (create, edit, ready, draft, close, merge, comment), `issue comment`, `issue-list`, `ci-failed` |
| lint | `taskfiles/lint.yml` | 99 | `lint`, `lint:text` (a file, a string, or stdin), and two checks |
| watch | `taskfiles/watch.yml` | 171 | The pull request watcher, with polling, a pid file, and the exit codes |
| guard | `taskfiles/guard.yml` | 654 | The `PreToolUse` hook, moved from `hooks/vcs-guard.sh` |
| Two checks | in `lint.yml` | in the 99 | `lint:frontmatter` and `lint:doc-paths` |
| Tests | `taskfiles/test.yml`, `taskfiles/test-tasks.yml` | 654, 468 | The guard table, and tests for forge, lint, watch, and the checks |

The tasks keep the call names of the base commit: `task -x forge -- pr-status 277` and
`task -x watch -- 277`. `hooks/vcs-guard.sh` still reads a `task forge` call as a script call.
The hook command in `.claude/settings.json` is now `task -x guard`.

This change deletes these loose files, with their tests:
`forgejo-pr-status.sh`, `forgejo-pr-list.sh`, `forgejo-pr.sh`, `forgejo-issue-list.sh`,
`forgejo-ci-failed.sh`, `watch-pr.sh`, `lint-prose.sh`, `vcs-guard.sh`, `check-frontmatter.sh`,
`check-doc-paths.sh`, `task-diagnose.sh`. The two symlinks `bin/watch-pr.sh` and
`bin/lint-prose.sh` and the symlink `.claude/hooks/vcs-guard.sh` go too.

An unknown name after `forge --` still runs the old `tools/forgejo/forgejo-<name>.sh` when that
script still exists. This keeps the repo working while the rest of the scripts wait.

## Decisions shared with the Go plan

| Decision | How Plan B keeps it |
|---|---|
| Commands name no host | The git remote picks the host. `detect` reads `remote.origin.url` |
| Detection order | `FORGE` variable, the remote host (`github.com`), the built-in list (`git.grey.ooo`), the file `~/.config/agent-tools/hosts`, then a probe of `/api/v1/version` |
| Forgejo transport | `curl` on the plain web API. No `fj` and no `tea` program |
| Forgejo credential | `FORGEJO_TOKEN`, then a `~/.netrc` line for the host, then the token of the matching login in the `tea` config. The token reaches `curl` through a private file |
| GitHub transport | `gh api`, with `GH_HOST` set from the remote |
| Write scope rule | `write_guard` runs before the first request of a write. A write outside the host and owner of origin exits 64 |
| Output and exit codes | Plain tab-separated rows with no header. The same codes as Plan A. The watcher keeps 0 to 4, and keeps 5 for a second watcher |
| Lint before every send | Each title, body, and comment goes through `lint_send` before any request |
| No shims | The callers call `task`. The only bridge is the fall-through to a script that hasn't moved yet |

The first version of the transport read only `~/.netrc`, as the old library did as its last
choice. This machine has a `tea` login and no netrc. The first call to open this pull request
failed with exit 77. The credential chain in this table fixes it. Plan A records the same fact.

## How a task runs

Task has no function call between tasks. It does have variables, and it pastes a variable into a
command. So `taskfiles/lib.yml` holds the shared shell code as one variable, `FORGE_LIB`. A task
starts its command with `{{.FORGE_LIB}}`. Every call parses all 281 lines again.

Task runs a command in its own Go shell, `mvdan/sh`. It isn't Bash. Each command is a separate
shell. A function from one command doesn't exist in the next command of the same task. So each
task keeps its logic in one command.

Arguments keep their shape. A command starts with `set -- {{range .CLI_ARGS_LIST}}{{. | shellQuote}}
{{end}}`. A title with spaces, an apostrophe, a double quote, or a dollar sign stays one word.
Tests prove this.

### Exit codes and `-x`

Task turns every failed command into exit 201 unless the caller passes `-x`. There is no setting
or variable for it. Plan B has no loose script for it, so the library sets an `EXIT` trap. The
trap prints one line with the real code and its meaning. A call without `-x` still tells the
caller what went wrong. With `-x` the shell gets the real code. A test checks both cases.

The cost is small but real. Every command carries the trap. The trap can't tell if the caller
passed `-x`, so it prints its line in both cases. Task also prints its own line (`task: Failed to
run task ...`) on stderr, even with `-x`. Callers who read stderr see both lines.

### A consuming project

A project includes the root file:

```yaml
includes:
  agent-standards:
    taskfile: .claude/agent-standards/Taskfile.yml
    flatten: true
```

Flattened includes share variables, so `FORGE_LIB` reaches every file. The root include also
brings `ROOT_DIR`, which points at the standards checkout. Each task that acts on the caller's
repo sets `dir: '{{.USER_WORKING_DIR}}'`. The hook command `task -x guard` finds the include from
the project folder. A project with no include has no guard. The old hook failed the same way when
its symlink was missing.

## What broke in the Task shell

A probe or a failing test found each row. "Silent" means the shell gave no error.

| Bash feature | In the Task shell | Workaround used |
|---|---|---|
| `set -e` | On by default. A plain `out=$(cmd); st=$?` ends the task when `cmd` fails. This broke the conflict test of the watcher | `out=$(cmd) \|\| st=$?`, or `set +e` at the top of a script that never used `-e` |
| `continue` inside a `case` clause | Bug. The rest of the clause still runs. Silent. It made the guard lint a file that didn't exist | A flag and an `if` |
| `read -t`, `read -d` | Error: invalid option | Read lines. The guard record format changed to one record on each line |
| `printf -v`, `printf --` | Silent wrong output. `-v` prints as text | `printf '%s\n' ...` and a plain assignment |
| `printf '%(%s)T'` | Error: invalid format char | `date +%s` |
| `exec 3>&1` and `>&3` | Error: unsupported redirect fd | None needed. Don't use extra file descriptors |
| `trap ... INT` and `TERM` | Error: invalid signal specification | None. See the limits |
| `kill` | Error: unsupported builtin | `/bin/kill` |
| `$!` | Silent wrong value (`g1`, not a pid) | Start a background job in an outside `bash -c` |
| `$BASHPID` | Empty | `$$` is the pid of the Task process |
| `${BASH_SOURCE[0]}` | Empty. 91 of the scripts use it to find their own folder | `{{.ROOT_DIR}}` and `{{.TASKFILE_DIR}}` |
| A function in another command | Doesn't exist. Each command is a new shell | Put the whole logic in one command |
| A double open brace | Task reads it as a template. Any `${x//{{...}}}` or jq text with it breaks | Avoid it, or write `{{"{{"}}` |
| YAML flow style | A one-line command with quotes doesn't parse | Use a block scalar for every command |
| A block scalar continuation | A line at column 0 inside a command ends the scalar. This hit two tests | Build multi-line text with `printf` |

These worked without a change: arrays, `local`, `[[ =~ ]]` with `BASH_REMATCH`, process
substitution, `mapfile`, `declare -A`, `${x,,}` and `${x^^}`, here-strings, `$'...'`, `pipefail`,
`set -u`, here-documents, `command -v`, and an `EXIT` trap that reads `$?`. Piped stdin reaches a
command, with or without `interactive: true`.

## Measurements

Counts come from `git ls-files` at base commit `ecbe03d` and at the tip of the branch.

### Size

| Measure | Before | After |
|---|---|---|
| Loose scripts in the repo (symlinks count) | 128 | 106 |
| Lines in loose scripts | 20177 | 15547 |
| Slice scripts (11 files) | 1819 lines | 0 |
| Slice tests (8 files) | 1906 lines | 0 |
| Slice logic in YAML (lib, forge, lint, watch, guard) | 0 | 1546 lines |
| Slice tests in YAML | 0 | 1122 lines |
| Root `Taskfile.yml` | 130 lines | 79 lines |

The slice logic got 15 percent smaller. Most of the gain is that Plan B drops the `fj` and `tea`
tool picking, as Plan A does. The guard moved with no change in size. It has 632 lines of shell
and Perl, in a YAML block.

### How many scripts could move

| Class | Files | Note |
|---|---|---|
| All loose scripts at base | 128 | 73 real programs, 16 symlinks, and 39 tests |
| Moved in this slice | 22 | 11 programs, 8 tests, and 3 symlinks |
| Left, and blocked by a missing feature | 5 programs | See the list below |
| Left, with a `kill` call | 2 programs | `/bin/kill` fixes it |
| Use `continue` or `break` | 46 files | Each needs a review for the `case` bug |
| Source another file | 59 files | Task can't source. The library variable replaces it, at the cost of a paste in each command |

The five blocked programs:

| Program | Missing feature |
|---|---|
| `bin/worktree-fleet.sh` | `exec` with a file descriptor |
| `tools/worktree-fleet/session/headroom.sh` | `exec` with a file descriptor |
| `tools/worktree-fleet/worktree/common.sh` | `exec` with a file descriptor, and `$!` |
| `tools/forgejo/forgejo-ci-log.sh` | A signal trap |
| `tools/forgejo/forgejo-runners.sh` | A signal trap |

The two `remove.sh` scripts call `kill`. Fleet management starts background jobs and holds file
descriptors. Plan B can't do that in a Task command. Those programs need a rewrite, or a loose
script. A loose script breaks the rule of Plan B.

On paper Plan B can reach 68 of the 73 programs. This slice moved 11. The count is a lower
bound on the work, because 46 files need a review and 59 files need the library paste.

### Speed

| Measure | Old script | Task |
|---|---|---|
| Usage error, no network, a typical run | 10 ms | 30 ms |
| `task --list` | not applicable | 30 ms |
| `pr-status 277`, live, five runs | 2.8 to 3.6 s | 2.4 to 5.8 s (1.3 to 1.9 s on a quiet run) |
| Prose lint of one line | 50 ms | 80 ms |
| One guard call (`PreToolUse`) | 63 ms | 80 ms |

The live call is network bound. The old script spent most of its time in `tea`. The new code uses
`curl` directly. Task adds about 20 ms to each call. This is small.

### Tests

| Measure | Old | New |
|---|---|---|
| Slice assertions, not the guard | 756 | 93 |
| Slice test time, not the guard | about 49 s | about 10 s |
| Guard table | 416 rows, 41.6 s | 407 rows, 47 s |
| All shell tests plus the Taskfile tests | not measured at base | 3 min 4 s |

The new forge and watch tests cover 12 percent of the old assertions. This is a gap. The old tests
checked the tool picking of `fj`, `tea`, and `curl`. That part left on purpose. But most of the
rest isn't ported. A fair port needs about four times the test lines that this slice wrote.

The guard table lost 10 rows. Those rows compared the hook with a library function. The hook and
`lib.yml` now each hold a copy of the claim-line test, and one row checks that the two copies match.

All 407 guard rows pass. The first full run passed 403 of 416. The line `set +e` brought it to
409 of 416. The `continue` rewrite fixed the other rows. Both changes are in the table of broken
features.

### Test approach

A test is a Task task. It builds a scratch git repo. It puts a fake `curl` and a fake `gh` first
on `PATH`. A route table gives the answers, and a log keeps each call. A write body lands in a
file, so a test can read it. The watcher test uses a real bare repo with refs, so `git merge-tree`
runs for real. The old `forgejo-test-lib.sh` did the same job with a fake `fj`, `tea`, and `curl`.

`task test:taskfile` runs all five suites. `task test` runs the shell tests that remain, then
`task test:taskfile`.

## Limits of the Task-only plan

| Limit | Effect |
|---|---|
| No signal traps | The shell can't trap `INT` or `TERM`. On macOS a killed watcher left its pid file and its two refs. On the Linux runner the same kill left no pid file. The cleanup depends on the platform. `--status` sees a dead pid with `kill -0` in both cases. A `sleep` child outlives the killed Task process on macOS |
| No Bash | 5 programs can't move without a rewrite. Another 46 files need a review |
| No shared function | A 281-line paste in every command. A change to the library changes every command |
| No shellcheck on the logic | `lint:shell` reads `*.sh` files only. Nothing checks the shell inside YAML. `task -n -v <name>` prints the compiled text. A manual run of ShellCheck on that text found 5 to 25 findings per task, mostly unused variables. Nobody wired it into CI |
| No typed code | A black-box test is all there is. There is no unit test of a function |
| Weak errors | The shell says `unsupported builtin` with no line number. `set -x` helps. A wrong `printf -v` gives no error |
| `-x` is a convention | A caller that forgets `-x` gets 201 and a stderr line, not the real code |
| Guard keeps its Perl | The guard needs `perl`, `jq`, and `grep` as before. Plan B moved it. It didn't simplify it |
| Prose lint stays outside | Vale, `jq`, and PHP stay. See below |
| Docs sweep not done | 54 lines of Markdown still name a deleted script. The change fixes the three broken links |
| Test coverage thin | 93 assertions replace 756 |
| Task writes to stdout in CI | When the runner sets `GITHUB_ACTIONS`, as Forgejo Actions does, Task prints a `::error title=...` line on stdout for each failed command. A failing `--status` or `ci-failed` then adds that line to its rows. A test or a caller in CI must unset `GITHUB_ACTIONS`. A Go program prints nothing it didn't mean to print |
| Tool versions leak in | The first CI run failed on a jq program that jq 1.8 on this machine accepts and the older jq of the runner rejects. The Task shell checks nothing about the tools it calls. A compiled program with a typed JSON reader has no such gap |

## The `gh` path

GitHub fits with little code. The Forgejo and GitHub APIs share the shape of a pull request, an
issue, a status list, and a comment. So `api` is the only function that differs. It calls `curl`
for Forgejo and `gh api` for GitHub. Five items need a branch:

- GitHub has check runs. `status_rows` adds them and maps them to the four words of Forgejo.
- GitHub lists pull requests as issues. `issue-list` drops them.
- GitHub marks a draft with a field. Forgejo marks it with a title that starts with `WIP:`.
- GitHub flips a draft with GraphQL. `ready` and `draft` exit 70 on GitHub.
- GitHub gives no job log over the plain API without a zip download. `ci-failed` reads the check runs
  instead, and the last column holds the title of the check output.

A fake `gh` tests the GitHub path. No live GitHub call ran. The write scope rule holds on both
paths, and a test proves it.

## Install and distribution

Plan A builds `agent-tools` and also ships Task. Plan B ships only Task. So Plan B is a strict
subset of the Plan A distribution job.

| Question | Answer |
|---|---|
| Who builds Task | Nobody here. The go-task project builds it. A pinned release is the source |
| Who ships it to a machine | A person (`brew install go-task`), or `install.sh` once it learns to |
| Who ships it to CI | The image owner, or a step in each job. This change adds an install step to the guard, installer, frontmatter, doc-path, and tracker-prose jobs, with the version pinned at 3.54.0 |
| Network at run time | The step reads `taskfile.dev` and GitHub on every CI run. Plan A plans to build Task in its own release job and avoid that |

The container image `ghcr.io/matthewbaggett/act-runner:php8.5-tools` is the better home. Move the
install step there when someone owns the image.

## Readability and review

| Point | Result |
|---|---|
| Reading shell in YAML | Fine in a block scalar. Every line sits eight spaces in. An editor shows no shell syntax colors |
| Review of a diff | A diff of a task shows shell lines as before. A change to `lib.yml` shows once but acts in every command |
| Moving a script into YAML | The guard moved with `sed` and six hand edits. The text diff to the old file is small |
| Finding a line in an error | Task gives no line number. Search the Taskfile for the text |
| Moving it back | Easy. A command body is a script body. Copy it out |

## The prose lint

`task lint:text` replaces `tools/vale/lint-prose.sh`. It runs Vale with the `.vale.ini` of the
checkout, so it needs `vale` and `jq`. Exit 65 means a finding. Exit 69 means a missing tool. The
old script gave 1 and 2.

The PHP script `tools/vale/lint-prose-quality.php` isn't a shell script. Plan B leaves it as it
is. It still needs PHP and Vale. Plan A plans an in-process lint in Go, with Vale as the oracle.
Plan B can't offer that, because it has no code of its own.

The remaining Forgejo scripts call `task lint:text` through `forgejo_lint_file`. So they now
need `task` on `PATH`. The old design took the linter from a path beside the library, which a
`PATH` entry couldn't change. The new design trusts the `task` on `PATH`. This is a small
security step back. The guard refuses a `PATH=` change in the same line as a script call.

## Side by side with the Go plan

| Point | Plan A: one Go program | Plan B: Task only |
|---|---|---|
| Code to ship | One compiled program, four platforms | None. Task is third party |
| New runtime need | The binary, and Task | Task |
| Language of the logic | Go, typed, with unit tests | Shell in YAML, black-box tests |
| Bash limits | None | 5 programs blocked, 46 files to review |
| Signals and background jobs | Native | None |
| Shared code | Packages | A 281-line paste in each command |
| Static checks of the logic | `go vet`, the compiler, a linter | None wired. ShellCheck works on compiled text by hand |
| Startup per call | A few ms | About 30 ms |
| Prose lint | Possible in process | Vale and PHP stay |
| GitHub through `gh` | An adapter | A branch in `api` plus five small branches |
| Guard | Rewrite in Go, with a real parser | Moved as it was, still Perl |
| Test cost | Unit tests plus a fake host | A fake `curl` and `gh`, more lines for the same cover |
| Cost to start | High. A new repo layout and a build | Low. A slice took one session |
| Cost to finish | Medium. A planned port | High for the 5 blocked programs, the 46 reviews, and the docs sweep |
| Exit-code fidelity | Native | Needs `-x`. A trap gives a hint without it |
| Failure of the include | Not applicable | A project with no include has no guard |
| Reversible | Yes, but a build to undo | Yes. Copy a command out |

## Recommendation

Take Plan A for the long run. Use Plan B as the first step.

Plan B can reach 68 of the 73 programs, on paper. It's the right shape for the many small
forge, lint, and check commands. The Task runner is already decided and already in Plan A. So
the Taskfile work isn't wasted.

Plan B shouldn't take the fleet scripts, the watcher in production, or the guard. Those need
signals, background jobs, or a real parser. The Task shell fails at all three. A watcher whose
cleanup depends on the platform is a fault that Plan A doesn't have. A guard that has 650
lines of Perl in YAML is harder to trust than a Go program with unit tests.

The order of work that costs least:

1. Merge the Taskfile layer, the `forge` read commands, and the lint tasks. They work now.
2. Keep the watcher and the guard on Plan A. Build them in Go.
3. Port the remaining forge writes, labels, and milestones to Go as well. The fake-host tests
   transfer.
4. Do the docs sweep once, after the names settle.

## What this change left undone

- The docs sweep. 54 lines of Markdown, in `README.md`, `docs/Topics/`, and `skills/`, still name
  a deleted script. Only the broken links have a fix.
- Test coverage. 93 assertions replace 756.
- A live GitHub run. Only a fake `gh` ran.
- The CI jobs that moved depend on a fresh install of Task from the go-task site on each run.
  All 20 checks of the pull request passed at the last commit, after four fixes of faults that
  only the runner showed. `markdownlint`, Vale, ShellCheck, and `alex` also ran clean.
- The ShellCheck run on compiled task text is manual.
- `hooks/stop-recap.test.sh` fails at base and still fails. This change didn't cause it.
