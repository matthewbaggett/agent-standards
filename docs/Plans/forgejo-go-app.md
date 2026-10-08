# Plan: One binary for agent tools

This plan is a design note. It adds no code. It asks whether to replace the Bash scripts of
`tools/forgejo/` with one Go program, named `agent-tools`. The program works on Forgejo and on
GitHub. It reads the git remote to pick the host. The [script pack
plan](forgejo-script-pack.md) holds the design that the scripts follow today.

Written on 2026-10-08 from `main`. The pack has about 20 scripts and 20 test files. Together
they hold 7,759 lines.

## The name

The binary is `agent-tools`. No command in it names a host. `agent-tools pr status 277` works
on a Forgejo repo and on a GitHub repo. The remote decides. See [Hosts](#hosts).

| Group | Commands | Holds |
|---|---|---|
| Forge | `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `ci`, `statuses`, `workflow`, `protection`, `runners`, `secret`, `stopwatch` | What a host offers: pull requests, issues, CI |
| Lint | `lint` | The ASD-STE100 prose lint |
| Watch | `watch pr`, `watch notify` | The PR watcher and the failure notifier |
| Door | `guard`, `mcp`, `version` | Entrypoints and housekeeping. See [Entrypoints](#entrypoints) |

The user decided on 2026-10-08 that the tool covers Forgejo, the lint, and the watchers. The
user decided that the tool also wraps `gh`, and that a command name must not carry the name of
a host.

## Why change

| Pain today | What Go does |
|---|---|
| Each script tries `fj`, then `tea`, then `curl`. Each tool has quirks the library hides | One HTTP client calls the Forgejo API. No tool fallback |
| `fj pr comment` prints no comment id. `fj` has no body-from-file. `tea api` exits 0 on a 404 | The quirks go away with the tools |
| `forgejo-lib.sh` needs `perl`, `jq`, and `curl` | One static binary |
| `forgejo-test-lib.sh` (401 lines) fakes the tools | `go test` with `httptest` fakes the server |
| About 20 script names to learn | One command: `agent-tools pr create` |
| Every writing script must call the lint. A new script can forget | One send function. Every write goes through it |
| A GitHub repo calls `gh` direct. It has no lint gate, and its own output shape | The same commands, the same rows, and the same lint gate on both hosts |
| Each place that needs the tooling has its own copy of the logic | One core. Many thin entrypoints. See [Entrypoints](#entrypoints) |

## What stays the same

- The output is tab-separated text, with no header. Skills parse it today. The GitHub adapter
  prints the same columns as the Forgejo adapter.
- The exit codes stay: 0 ok, 1 failed, 64 usage, 65 lint finding, 69 no tool or no linter, 77
  token refused. One code is new. See [Hosts](#hosts).
- The text always comes from a file, never from the command line.
- The lint runs on every title, body, and comment, before any request, on both hosts. Nothing
  turns it off.
- The prose lint rules stay the YAML files of `tools/vale/styles/`. The app runs them in
  process. See [In-process prose lint](#in-process-prose-lint).
- Stderr names the adapter, as `agent-tools: forge=forgejo via=api`.

## Hosts

The tool reads the git remote. It never takes a host name on the command line. The user
decided this on 2026-10-08.

```mermaid
flowchart LR
  R["git remote get-url origin"] --> P["Parse the host<br/>https, ssh, scp forms"]
  P --> K{"Known host?"}
  K -- "github.com" --> GH["GitHub adapter"]
  K -- "listed in config" --> L["Adapter named there"]
  K -- "unknown" --> Q["Probe the host API<br/>once, then cache"]
  Q -- "Forgejo answers" --> FJ["Forgejo adapter"]
  Q -- "GitHub answers" --> GH
  Q -- "nothing answers" --> X["Exit 69 and say why"]
  L --> FJ
```

### How the tool picks an adapter

| Step | Rule |
|---|---|
| 1 | `FORGE=forgejo\|github` forces an adapter. A test and a mirror need it |
| 2 | `--remote <name>` names a remote. The default is `origin` |
| 3 | A built-in list maps a host to an adapter: `github.com` to GitHub, `git.grey.ooo` to Forgejo |
| 4 | `~/.config/agent-tools/hosts.yml` adds a host, such as a GitHub Enterprise host |
| 5 | An unknown host gets one probe of its API. The tool caches the answer next to the config |
| 6 | No answer exits 69, and the message names the host and what the probe tried |

A run outside a git repo needs `--repo owner/name` and `FORGE`. Without them the tool exits 64.

### The two adapters

| | Forgejo | GitHub |
|---|---|---|
| Transport | The Forgejo API over HTTP, in Go | `gh api`, so the tool reuses the `gh` login and `GH_HOST` |
| Login chain | `FORGEJO_TOKEN`, then `~/.netrc`, then the `tea` config | `GH_TOKEN`, then `GITHUB_TOKEN`, then the `gh` login |
| Never read | The `fj` keyring | The `gh` keyring by hand. Only `gh` reads it |

The GitHub transport is one small interface. A later change can swap `gh api` for direct HTTP
with the token of `gh auth token`, and no command changes. See [Open questions](#open-questions).

### What a host can't do

The two hosts don't offer the same features. Forgejo has time tracking, stopwatches, an
instance-wide runner list, and a manual workflow dispatch. GitHub has no time tracking and
no stopwatch.

| Rule | Why |
|---|---|
| An adapter lists the commands it supports | A command asks the adapter, so it knows before it sends a request |
| An unsupported command exits 70 with a message that names the host | A skill must tell "not here" from "failed" |
| A command that both hosts support prints the same columns | Callers don't branch on the host |

Exit 70 is new. The table of [exit codes](#what-stays-the-same) gains one row: 70, the host
doesn't offer this.

### The write scope rule

The old rule says to never use `gh`. Its aim is narrower. A project on `git.grey.ooo` must
never write to GitHub, and chiefly never to the `manuevo-tech` org. The user said so on
2026-10-08. The wrapper can enforce the aim itself, so the plan states the aim as a rule and
drops the ban on a binary.

| Rule | Detail |
|---|---|
| A write targets the host and the owner of the `origin` remote of the checkout | A checkout of a `git.grey.ooo` repo writes to `git.grey.ooo`. It never writes to GitHub |
| A read may target any host the tool knows | A read changes nothing. `--repo` and `--remote` may name another host for a read |
| A write to a different host or owner needs a checkout of that repo | A skill that opens a pull request on another org works from a clone of that org's repo. The `port-to-sw-agents` skill does this today |
| `hosts.yml` can lift the rule for one host | A line `write: allow` for a host is the only way. A repo can't lift it for another |
| A write that breaks the rule exits 64 and names both hosts | The message says which rule applies, and which checkout to use |

The GitHub mirror of a Forgejo repo falls under the same rule. A write to it breaks the rule,
so the tool needs no flag for it.

## Entrypoints

Every place that needs the tooling gets a thin door over the same core. A door holds no
logic. It passes its arguments to a command and returns the exit code.

| Door | Used by | Status |
|---|---|---|
| Skills and agents | `/babysit-ci`, `/triage-loop`, `/issue-triage` | Decided |
| Terminal | A person | Decided |
| Forgejo Actions | CI lint, watch, and the release build | Decided |
| Task runner | `task check`, `task lint`, `task test`, and `task build` call the binary. `CLAUDE.md` names only `task`. Shipped in this pull request | Decided |
| Git hooks | `pre-commit` and `pre-push` run `agent-tools lint` | Decided |
| Claude Code hook | `agent-tools guard` replaces `hooks/vcs-guard.sh` and its Vale call | Proposed |
| Go programs | Another Go tool imports `pkg/forge` or `pkg/prose` | Proposed |
| Model Context Protocol (MCP) server | `agent-tools mcp` offers each verb as a typed tool | Proposed |

The guard keeps the aim of today's `gh` ban, which is the [write scope rule](#the-write-scope-rule).
A direct `gh` call can write anywhere, and the guard can't read where. So the guard refuses a
direct `gh` write in a checkout whose `origin` isn't on GitHub. In a checkout whose `origin` is
on GitHub, the guard refuses it too and points to `agent-tools`, because only `agent-tools`
runs the lint gate. An agent that wants GitHub calls `agent-tools`, and the tool calls `gh`
itself. Phase 8 rewrites the "never use `gh`" text in `CLAUDE.md` and `VCS.md` to state the
aim, with the reason.

A report with diagrams of the doors and the layers backs this section. Each door has an example
in the report.

## Command map

The first word is the noun. The second word is the verb. A script of today becomes a verb
group, so the pack keeps its shape.

| Script of today | Command | Kind | Hosts |
|---|---|---|---|
| `forgejo-pr-status.sh` | `agent-tools pr status <n>` | Read | Both |
| `forgejo-pr-list.sh` | `agent-tools pr list` | Read | Both |
| `forgejo-pr.sh` | `agent-tools pr create\|edit\|ready\|draft\|close\|merge\|comment` | Write | Both |
| `forgejo-issue-list.sh`, `-new`, `-view`, `-timeline` | `agent-tools issue list\|new\|view\|timeline` | Read | Both |
| `forgejo-issue.sh` | `agent-tools issue create\|edit\|label\|close\|comment` | Write | Both |
| `forgejo-comment.sh` | `agent-tools comment list\|edit\|delete` | Read and write | Both |
| `forgejo-label.sh`, `forgejo-milestone.sh` | `agent-tools label ...`, `agent-tools milestone ...` | Read and write | Both |
| `forgejo-statuses.sh` | `agent-tools statuses <sha>` | Read | Both |
| `forgejo-ci-runs.sh`, `-jobs`, `-failed`, `-log` | `agent-tools ci runs\|jobs\|failed\|log` | Read | Both |
| `forgejo-protection.sh` | `agent-tools protection` | Read | Both |
| `forgejo-secret.sh` | `agent-tools secret ...` | Read and write | Both |
| `forgejo-workflow.sh` | `agent-tools workflow dispatch` | Write | Both |
| `forgejo-time.sh`, `forgejo-stopwatch.sh` | `agent-tools time ...`, `agent-tools stopwatch list` | Read and write | Forgejo only |
| `forgejo-runners.sh` | `agent-tools runners` | Read | Forgejo only |
| `lint-prose.sh` | `agent-tools lint <file>` | Read | No host |
| `watch-pr.sh` | `agent-tools watch pr <n>` | Read, long poll | Both |
| `notify-on-failure.sh` | `agent-tools watch notify` | Read, long poll | Both |

The Hosts column is a first guess. Phase 2 checks each command on the GitHub API.

No shim keeps an old name. See [Cutover without shims](#cutover-without-shims).

## Layout

The code lives in `tools/agent-tools/`. The user decided this on 2026-10-08.

```text
tools/agent-tools/
  go.mod
  cmd/agent-tools/main.go    argument parsing and exit codes
  internal/cmd/<noun>/       the command layer, one package for each noun
  pkg/forge/                 the Forge interface, the row types, and the capability list
  pkg/forge/detect/          remote to adapter
  pkg/forge/forgejo/         the Forgejo adapter
  pkg/forge/github/          the GitHub adapter
  pkg/prose/                 the in-process linter
  pkg/watch/                 the poll loop for CI and merge state
  pkg/api/                   the HTTP client, paging, and error text
  pkg/auth/                  the login chain of each adapter
  pkg/out/                   tab-separated output and the cleaner
  pkg/gate/                  lint, then send
  pkg/testserver/            fake Forgejo and GitHub servers for tests
```

Each Bash script stays in `tools/forgejo/` until the cutover of its group deletes it.

| Rule | Why |
|---|---|
| A command talks to `pkg/forge.Forge`, never to an adapter | A new host is a new adapter. No command changes |
| An adapter turns the answer of a host into the shared row types | The output code never sees a host field |
| The services and the core sit in `pkg/`, not `internal/` | Go refuses an import from `internal/`. Another Go program can import `pkg/` |
| The command layer stays in `internal/` | A door calls a command. No program imports one |
| A write takes text only through `pkg/gate.Send` | `Send` lints, then sends. A command can't skip the lint |
| A read command returns rows. `pkg/out` prints them | One place owns the tab format |
| A command never calls `os.Exit` | `main` maps an error to an exit code. A test can read the error |

## Auth

The user decided the Forgejo chain on 2026-10-08. The GitHub chain follows from the wrapper.

| Adapter | Order |
|---|---|
| Forgejo | 1. `FORGEJO_TOKEN`. 2. A `~/.netrc` line for the host. 3. The `tea` config: the `url`, `user`, and `token` of its login |
| GitHub | 1. `GH_TOKEN`. 2. `GITHUB_TOKEN`. 3. The login of `gh`, through `gh api` |

The Forgejo adapter never reads the `fj` keyring. The host of the user has a `tea` login and no
`~/.netrc`, so a netrc-only app would not run there.

## Costs and risks

| Risk | Note |
|---|---|
| The repo has no Go code | It needs a `go.mod`, a CI job, and a row in the quality gate table |
| Consuming projects symlink scripts from a submodule | A cutover deletes a script, so each bump needs matching caller changes. See [Cutover without shims](#cutover-without-shims) |
| No shim means a missing binary breaks every caller | `install.sh` and `/self-check` cover it. See [Distribution](#distribution) |
| Callers parse the output | A golden test for each command must prove the output is byte-equal to the old output |
| Two adapters double the checks | Each shared command needs a fake of each host. The row types keep the tests short |
| The two hosts differ in small ways | Draft state, mergeable state, and CI states have different names. Each adapter maps them to the same words |
| `gh` is a hard need for the GitHub adapter | A machine with no `gh` exits 69 on a GitHub remote, and Forgejo work stays unaffected |
| The watchers do long polling | Port them late. They need care with time and signals |
| The scope grew | One binary now holds a lint, a watcher, and two hosts. A bug in the core hits every part |

## Distribution

The user decided on 2026-10-08: CI builds the binaries. No machine needs Go. A `go run` shim
and committed binaries are out. The user also decided that no legacy shim stays.

| Piece | Rule |
|---|---|
| Build | A Forgejo Actions job cross-builds a static binary for `darwin` and `linux`, on `arm64` and `amd64`. That makes four binaries. It runs on every merge to `main` |
| Build Task | The same job builds `task` from a pinned release of the go-task source, for the same four platforms. See [Where the runner comes from](#where-the-runner-comes-from) |
| Publish | The job attaches the eight binaries (four of `agent-tools`, four of `task`), a `SHA256SUMS` file, and `install.sh` to a Forgejo release |
| Install | `install.sh` runs once on a machine. It downloads the binaries for the host OS and CPU, compares each with `SHA256SUMS`, and puts them at `~/.local/bin/agent-tools` and `~/.local/bin/task`. A mismatch exits 69 and installs nothing |
| Update | `agent-tools self-update` does the same steps for a newer release |
| Offline | An installed binary runs with no network |
| Login | The download uses the Forgejo login chain. See [Auth](#auth) |

`install.sh` isn't a shim. It wraps no command. It runs once, and every caller then calls
`agent-tools` on `PATH`. CI runs the same script in a step before it calls the tool.

A release for every merge breaks the idea of a `VERSION` file. A pull request can't name a
release that doesn't exist yet. So a consuming project can't pin a binary by a file in the
submodule. How a project pins or checks the version is open. See
[Open questions](#open-questions).

A consuming project on GitHub has no access to a release on `git.grey.ooo` by default. How
that project fetches the binary is open too.

## Cutover without shims

No old script name stays. A script goes away in the same pull request that moves its callers.
This keeps one way to do each job, but it means a hard edge at each cutover.

| Step | Rule |
|---|---|
| One group at a time | A cutover covers one group: the PR commands, then the issue commands, then each other group |
| Same pull request | The pull request adds the Go command, changes every caller in this repo, and deletes the script and its test file |
| Callers in this repo | Skills, `docs/`, hooks, and workflows. A search for the script name must find nothing at the end |
| Consuming projects | They link scripts into `bin/` from the submodule. A submodule bump that deletes a script breaks the link. The bump pull request of the project must change its callers too |
| The check | `/self-check` reports a dead link to a deleted script, and a missing `agent-tools` on `PATH` |
| Order | The lint and the install path land first. Nothing can cut over before a machine has the binary |

Each cutover is a flag day for a consuming project. The plan accepts that, because a shim
would stay forever once a caller depends on it.

## Task runner

`CLAUDE.md` names one runner: [Task](https://taskfile.dev), also called go-task. The user
decided this on 2026-10-08. Task is a Go program. It reads a `Taskfile.yml`, a YAML file of
named tasks, and runs them with `task <name>`. It ships as one static binary.

| Rule | Detail |
|---|---|
| `CLAUDE.md` tells an agent to run `task <name>` and nothing else | No script path, no `make`, no raw `go`, `fj`, `tea`, `gh`, or `agent-tools` call in the working rules |
| Each task calls a script or a binary inside | The task is the stable name. The command behind it can change |
| `task --list` is the menu | An agent reads it instead of guessing a command |
| Tracker work goes through `task -x forge -- <name> <args>` | Arguments after `--` reach the command, with quoting kept. A title with a space stays one word |
| A job with no host is its own task | `task -x lint`, `task -x test`, `task -x check`, `task -x ci-local`, and `task -x watch` |
| Add `-x` to a call | Without it, Task turns every failure into exit code 201 and hides the exit codes of the scripts: 64, 65, 69, 70, 77, and 0 to 4 of the watcher. Task has no setting for this |
| A failing task says why | A task that wraps a script calls `scripts/task-diagnose.sh` on failure. It prints one line that names the meaning of the exit code. A call without `-x` still tells the caller what went wrong |
| A missing job gets a new task | An agent adds it to `Taskfile.yml` and calls it. It never reaches for another tool |
| A consuming project includes the `Taskfile.yml` | `includes` with `flatten: true` keeps the names. A task that acts on the caller's repo runs in the folder where the caller typed `task` |

### What shipped in the draft pull request

The `Taskfile.yml` at the repo root exists. It wraps the Bash scripts that exist today:

| Task | Runs |
|---|---|
| `task check` | `lint`, `lint:shell`, `lint:frontmatter`, and `test` |
| `task lint -- <files>` | `tools/vale/lint-prose.sh` on each file. With no file, the Markdown that differs from `origin/main` |
| `task lint:text -- "<text>"` | The same lint on a string, or on text piped on stdin |
| `task test -- <pattern>` | Every tracked `*.test.sh`, or the ones whose path has the pattern |
| `task forge -- <name> <args>` | `tools/forgejo/forgejo-<name>.sh` |
| `task watch -- <index>` | `tools/forgejo/watch-pr.sh` |
| `task ci-local -- -j <job>` | `act` |

`CLAUDE.md` now names only `task`. Every skill and doc in this repo calls `task -x …` in place
of a script. The Claude Code guard, `hooks/vcs-guard.sh`, reads a `task -x forge -- <name>`
call as it reads the script call, so the lint pre-check and the `PATH` rule still apply.
When `agent-tools` ships, each cutover changes the body of a task. A command such as
`task -x forge -- pr-status 277` then becomes `agent-tools pr status 277` inside the task,
and the `CLAUDE.md` example changes with it. Phase 1 adds the tasks `build` and `install`
for the Go program.

`task check` doesn't cover everything CI covers. CI also runs markdownlint, actionlint, the
SVG check, and gitleaks. Those need tools that this machine may lack.

Some pages still say `make lint-markdown`. The repo has no Makefile. Phase 8 fixes those
pages.

### Where the runner comes from

| Piece | Source |
|---|---|
| The `Taskfile.yml` | This repo. It sits at the root. A consuming project includes it |
| The `task` program | The open-source go-task project, `github.com/go-task/task`, from taskfile.dev |
| Today | A person installs it, for example with `brew install go-task`. This machine had none, so the tests of this change ran a copy built with `go install` |
| Planned | The user decided on 2026-10-08 that CI builds it. The release job builds `task` from a pinned version of the go-task source for four platforms, and publishes the binaries beside `agent-tools`. `install.sh` installs both. A machine needs no package manager, no Go, and no access to the go-task site |

The pin is one line in the release job. A bump of the pin is a normal pull request. The job
checks the go-task licence file, which is MIT, and ships it beside the binaries.

## Own repository

The user raised on 2026-10-08 that the Go project may move to its own repo. This section is a
proposal. Nothing moves yet.

| Question | Proposal |
|---|---|
| Name | `Grey.ooo/agent-tools` on `git.grey.ooo` |
| What moves | `tools/agent-tools/` with its tests, `install.sh`, and the release job. The Go code owns its own `go.mod`, versions, and releases |
| What stays | The rules, the docs, the skills, the hooks, and the `Taskfile.yml`. This repo stays the home of the working rules |
| The lint rules | The binary embeds `tools/vale/styles/`. The new repo needs them at build time. See [Open questions](#open-questions) |
| Releases | A release of the new repo holds `agent-tools`, `task`, `SHA256SUMS`, and `install.sh`. A merge to `main` of the new repo makes one |
| Pinning | A repo that installs the tools needs a way to say which release it wants. This repo can hold that line, which also answers the pin question |
| Phases | Phases 0 and 1 run in the new repo. The cutovers (phase 5) run here, because the callers live here |

A split gives the Go code its own tests, its own releases, and its own history. It costs a
second repo to keep in step with this one. The plan stays in this repo until the user decides.

## In-process prose lint

Today every write calls `tools/vale/lint-prose.sh`. That script needs `vale`, `jq`, and a
temp file. The goal: the binary lints the text itself, with the same rules.

### What the source shows

| Finding | Source |
|---|---|
| Vale is Go and MIT-licensed | `github.com/vale-cli/vale/v3` |
| The app can't import it | All the code sits under `internal/`. Go refuses an import of that |
| The rules are data | 58 YAML files in `tools/vale/styles/` |
| Only six rule kinds occur | `existence` (37), `substitution` (9), `metric` (7), `occurrence` (1), `capitalization` (1), `conditional` (1) |
| Vale needs three libraries | `goldmark` for Markdown, `jdkato/prose` for sentences and syllables, and `regexp2` for lookaround |
| The rules use lookaround | 41 patterns use `(?!`, `(?<!`, `(?=`, or `(?<=`. Go's `regexp` can't run them. `regexp2` can |

### Options

| Option | Verdict |
|---|---|
| Fork Vale into this repo | Rejected. About 22,000 lines of code, and most serve features this repo doesn't use: spelling, scripts, sequences. The six checkers the rules need fill 1,516 lines |
| Run Vale as WebAssembly | Rejected. It still ships Vale, and the build is hard |
| Drop the rules the port can't match | Rejected. Zero tolerance is the point of the lint |
| **Run the same YAML in a small Go engine** | **Chosen.** One rule source. No second copy of a rule |

### Design

The package `pkg/prose` has four parts.

| Part | Job |
|---|---|
| Loader | Reads the YAML. `go:embed` puts `tools/vale/styles/` and the `vale.ini` settings in the binary, so a rule change needs a new build, never a code change |
| Scoper | Turns Markdown into scoped text with `goldmark`. It skips code spans and fenced code. It marks headings, so heading rules read headings only |
| Checkers | One small checker for each of the six rule kinds. Each takes a rule and a text. Each returns findings with a line, a message, and a match |
| Metrics | Counts sentences, words, and syllables. Computes the seven readability scores over the whole text |

The checkers are the cheap part. A rule file already says what to match, what to print, and
how severe it is. Most of the work sits in the scoper, because Vale's sentence and scope rules
decide which text a rule sees.

The output keeps the format of `lint-prose.sh`: `line N: message`, a match line, a total,
exit 65 on a finding.

### Keeping it honest: Vale as the oracle

The port must give the same answer as Vale. A test proves it.

1. A corpus of text holds every doc in `docs/`, recent PR bodies and comments from the
   tracker, and hand-written cases for each rule.
2. A CI job runs real Vale, pinned to one version, over the corpus. It saves the findings.
3. `go test` runs the Go linter over the same corpus. It compares the findings: rule name,
   line, and match.
4. Any difference fails the build.

Vale stays a CI and developer tool. It's never a runtime need. The pre-push hook and the
`lint-prose-quality.php` repo lint keep using Vale for now.

### Limits

- The engine reads only the six rule kinds. A rule file of any other kind makes the loader
  fail, and the build fails with it. It never skips a rule without a sound.
- Sentence splitting and syllable counts can differ at the edge. The corpus test finds those.
  A metric rule that the test can't match gets a fixed fallback: the port rounds the same way
  Vale does, or the rule moves to a threshold with room.
- The PHP linter does diff scoping, code-comment masking, and a baseline. The port doesn't
  copy those. They serve repo files. The app lints only the text it sends.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 0 | The linter: `pkg/prose`, and an `agent-tools lint <file>` command. The CI job that runs Vale on the corpus | The corpus test shows no difference from Vale |
| 1 | Core: `pkg/forge` with the Forgejo adapter, `pkg/forge/detect`, `pkg/api`, `pkg/auth`, `pkg/out`, `pkg/gate`, exit codes. The release job, `install.sh`, and the `build` and `install` tasks | `install.sh` puts a working `agent-tools` on a clean machine, and `agent-tools pr status` matches the Bash output on a Forgejo remote |
| 2 | Reads on the Forgejo adapter: `pr-list`, `issue-list`, `issue-view`, `issue-timeline`, `statuses`, `ci-*`, `runners`, `protection`. Check each command on the GitHub API, and fix the Hosts column | A golden test passes for each. The Hosts column is final. The Bash scripts stay as the reference |
| 3 | Writes on the Forgejo adapter: `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `stopwatch`, `secret`, `workflow` | A test proves that a lint finding sends nothing |
| 4 | The GitHub adapter: the `gh api` transport, the login chain, the row mapping, and exit 70 | The same golden tests pass on a fake GitHub for every command that both hosts support |
| 5 | The cutover, one pull request for each group: `lint` first, then `pr`, `issue`, `comment`, `label` and `milestone`, `ci` and `statuses`, and each other group. Each pull request changes the callers and deletes the scripts and their tests. See [Cutover without shims](#cutover-without-shims) | A search for the deleted script names finds nothing |
| 6 | `agent-tools watch`: `watch-pr` and `notify-on-failure`. Build and cutover in one pull request | The old test cases pass on the Go code, on both hosts, and no script of the pair stays |
| 7 | The extra doors the user picks: the Claude Code hook, the MCP server, the Go import | Each door has a test, and calls the same core |
| 8 | Delete `forgejo-lib.sh` and `forgejo-test-lib.sh`. Rewrite [Forgejo-Scripts.md](../Topics/Forgejo-Scripts.md) as the page for `agent-tools`. Rewrite [the version control page](../Topics/VCS.md) so each command is a `task` call. Change the body of each task to call `agent-tools` | Nothing names a `.sh` script of the old pack, and every command in `CLAUDE.md` is a `task` call |

Each phase is its own pull request, and phase 5 is many. Phase 0 comes first, because the lint
is the riskiest part. If the port can't match Vale, the rest of the plan can still use
`lint-prose.sh` from Go with `os/exec`. No phase leaves two ways to do one job for long. A
script and its Go command exist together only from phase 2 until the cutover of their group.

## Test plan

| Layer | Tool | Proves |
|---|---|---|
| Unit | `go test` | Each parser, each row printer, each exit code, and the remote parser |
| Detect | A table of remote URLs | https, ssh, and scp forms, and a host with a port, each pick the right adapter |
| Fake Forgejo | `httptest` in `pkg/testserver` | Each command sends the right request and prints the right rows. A lint finding sends nothing |
| Fake GitHub | A fake `gh` first on `PATH`, backed by `httptest` | The GitHub adapter sends the right `gh api` calls and maps the rows |
| Golden | Saved output of the Bash script, for the same fake answers | The new output is byte-equal to the old output |
| Lint oracle | Real Vale in CI | The Go linter finds what Vale finds |
| Live | One read-only run on `git.grey.ooo`, and one on a GitHub repo, by hand | The fakes match the real hosts |

The old `*.test.sh` files and scripts stay until the cutover of their group. They're the
reference for the golden tests. The cutover pull request deletes them with the script.

## Open questions

1. Decide how a consuming project pins or checks the binary version when every merge makes a
   release. A `VERSION` file can't work. One option: `/self-check` compares the version of
   `agent-tools` with the commit of the submodule.
2. Decide how a project on GitHub installs a binary that a release on `git.grey.ooo` holds.
   One option: a mirror of the release on GitHub.
3. Decide if the Go project moves to its own repo. See [Own repository](#own-repository). If
   it moves, decide where the lint rules live. One option: the new repo takes the rules as a
   pinned copy of this repo. Another option: the rules move to the new repo, and this repo
   calls `agent-tools lint`.
4. Decide on the GitHub transport. The plan starts with `gh api`, which reuses the `gh` login.
   Direct HTTP with `gh auth token` needs no `gh` call per request.
5. Decide which tools count as watch tools. `watch-pr` and `notify-on-failure` are sure.
   `worktree-fleet` may join.
6. Decide which proposed doors to build: the Claude Code hook, the MCP server, the Go import.
7. Decide on the phase split. Phases 2 and 3 could merge.
8. Decide if the PHP repo lint should use the Go linter later. That drops Vale as a developer tool too.
