# Plan: One binary for agent tools

This plan is a design note. It adds no code. It asks whether to replace the loose scripts of
this repo with one compiled Go program, named `agent-tools`. The program works on Forgejo and
on GitHub. It reads the git remote to pick the host. The [script pack
plan](forgejo-script-pack.md) holds the design that the Forgejo scripts follow today.

Written on 2026-10-08 from `main`. The repo holds about 110 loose scripts and two PHP files, in
`tools/`, `bin/`, `hooks/`, `scripts/`, and `git-hooks/`. The Forgejo pack alone has about 20
scripts and 20 test files. Together they hold 7,759 lines.

## The name

The binary is `agent-tools`. No command in it names a host. `agent-tools pr status 277` works
on a Forgejo repo and on a GitHub repo. The remote decides. See [Hosts](#hosts).

The binary is the only runner. There is no task runner, no `Taskfile`, and no `Makefile` in
between. A skill, a doc, a hook, and `CLAUDE.md` call `agent-tools` and nothing else. The
user decided this on 2026-10-08: do away with the loose script files, and ship one compiled
program.

| Group | Commands | Holds |
|---|---|---|
| Forge | `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `ci`, `statuses`, `workflow`, `protection`, `runners`, `secret`, `stopwatch` | What a host offers: pull requests, issues, CI |
| Lint | `lint` | The ASD-STE100 prose lint |
| Watch | `watch pr`, `watch notify` | The PR watcher and the failure notifier |
| Check | `check commit`, `check secrets`, `check docs`, `check frontmatter`, `check svg`, `check tree`, `check wiring` | The scripts of `scripts/` and `tools/`, and the layout checks of the pre-push hook |
| Fleet | `worktree create\|remove\|pr`, `stack stop\|reap`, `ward`, `headroom` | `tools/worktree-fleet/` and the `bin/` scripts that call it |
| Setup | `install`, `self-check`, `self-update`, `version` | `bin/install.sh`, the wiring check, and the binary itself |
| Door | `guard`, `hook`, `mcp` | Entrypoints. See [Entrypoints](#entrypoints) |

The user decided these points on 2026-10-08. The tool covers Forgejo, the lint, and the
watchers. It wraps `gh`. A command name must not carry the name of a host. The tool replaces
every loose script. The Check, Fleet, and Setup groups are this plan's
first guess at where the other scripts land. See [Script inventory](#script-inventory).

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
| Git hooks | `.git/hooks/pre-commit` and `pre-push` link to the binary, which reads its own name | Decided |
| Claude Code hooks | `agent-tools guard` replaces `hooks/vcs-guard.sh`. `agent-tools hook <name>` replaces the other hook scripts | Decided |
| Go programs | Another Go tool imports `pkg/forge` or `pkg/prose` | Proposed |
| Model Context Protocol (MCP) server | `agent-tools mcp` offers each verb as a typed tool | Proposed |

The guard keeps the aim of today's `gh` ban, which is the [write scope rule](#the-write-scope-rule).
A direct `gh` call can write anywhere, and the guard can't read where. So the guard refuses a
direct `gh` write in a checkout whose `origin` isn't on GitHub. In a checkout whose `origin` is
on GitHub, the guard refuses it too and points to `agent-tools`, because only `agent-tools`
runs the lint gate. An agent that wants GitHub calls `agent-tools`, and the tool calls `gh`
itself. The aim now sits in `CLAUDE.md`. The last phase rewrites the "never use `gh`" text of the
version control page to state it too.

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

The code lives in `tools/agent-tools/`. The user decided this on 2026-10-08. The Go module root
is `tools/`, one folder up. The reason: the lint rules are `go:embed` files, and the embed can
only reach files inside the module. The rules stay in `tools/vale/styles/`. If the project moves
to its own repo, this reason goes with it. See [Own repository](#own-repository).

```text
tools/
  go.mod
  vale/styles/embed.go       builds the rule files into the binary
  agent-tools/
    cmd/agent-tools/main.go  argument parsing and exit codes
    internal/cmd/<noun>/     the command layer, one package for each noun
    pkg/forge/               the Forge interface, the row types, and the capability list
    pkg/forge/detect/        remote to adapter
    pkg/forge/forgejo/       the Forgejo adapter
    pkg/forge/github/        the GitHub adapter
    pkg/prose/               the in-process linter (built in phase 0)
    pkg/watch/               the poll loop for CI and merge state
    pkg/api/                 the HTTP client, paging, and error text
    pkg/auth/                the login chain of each adapter
    pkg/out/                 tab-separated output and the cleaner
    pkg/gate/                lint, then send
    pkg/testserver/          fake Forgejo and GitHub servers for tests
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
and committed binaries are out. The user also decided that no legacy shim and no loose script
stays.

| Piece | Rule |
|---|---|
| Build | A Forgejo Actions job cross-builds a static binary for `darwin` and `linux`, on `arm64` and `amd64`. That makes four binaries. It runs on every merge to `main` |
| Publish | The job attaches the four binaries and a `SHA256SUMS` file to a Forgejo release |
| Bootstrap | A machine has no binary yet, so one documented command fetches it. The command downloads the file for the host OS and CPU, compares it with `SHA256SUMS`, and installs it at `~/.local/bin/agent-tools`. It's text in the README, not a file in the repo. A mismatch installs nothing |
| Update | `agent-tools self-update` does the same steps for a newer release |
| Offline | An installed binary runs with no network |
| Login | The download uses the Forgejo login chain. See [Auth](#auth) |

CI runs the bootstrap command in a step before it calls the tool. A skill, a doc, or a hook
then calls `agent-tools` on `PATH`.

A release for every merge breaks the idea of a `VERSION` file. A pull request can't name a
release that doesn't exist yet. So a consuming project can't pin a binary by a file in the
submodule. How a project pins or checks the version is open. See
[Open questions](#open-questions).

A consuming project on GitHub has no access to a release on `git.grey.ooo` by default. How
that project fetches the binary is open too.

## Own repository

The user raised on 2026-10-08 that the Go project may move to its own repo. This section is a
proposal. Nothing moves yet.

| Question | Proposal |
|---|---|
| Name | `Grey.ooo/agent-tools` on `git.grey.ooo` |
| What moves | The Go module with its tests and the release job. The Go code owns its own `go.mod`, versions, and releases |
| What stays | The rules, the docs, the skills, and the settings. This repo stays the home of the working rules |
| The lint rules | The binary embeds `tools/vale/styles/`. The new repo needs them at build time. See [Open questions](#open-questions) |
| Releases | A release of the new repo holds the four binaries and `SHA256SUMS`. A merge to `main` of the new repo makes one |
| Pinning | A repo that installs the tool needs a way to say which release it wants. This repo can hold that line, which also answers the pin question |
| Phases | Phases 0 and 1 run in the new repo. The cutovers run here, because the callers live here |

A split gives the Go code its own tests, its own releases, and its own history. It costs a
second repo to keep in step with this one. The plan stays in this repo until the user decides.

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

## Script inventory

The binary replaces every loose script. This table is the first guess at where each family
lands. Phase 2 checks it, and the cutover of each family confirms it.

| Today | Count | Becomes |
|---|---|---|
| `tools/forgejo/*.sh`, `bin/watch-pr.sh` | 26 | `agent-tools pr`, `issue`, `comment`, `label`, `milestone`, `time`, `ci`, `statuses`, `workflow`, `protection`, `runners`, `secret`, `stopwatch`, and `watch` |
| `tools/vale/lint-prose.sh`, `bin/lint-prose.sh`, `bin/lint-prose-quality.php` | 3 | `agent-tools lint`. The PHP repo lint comes last. See [In-process prose lint](#in-process-prose-lint) |
| `scripts/check-*.sh`, `scripts/docs-only-change.sh`, `scripts/tracker-prose-*.sh`, `scripts/lib-attribution-pattern.sh` | 10 | `agent-tools check commit`, `secrets`, `docs`, `frontmatter`, `pin-direction`, `text`, and `docs-only` |
| `tools/svg/lint-svg.sh`, `tools/git/lint-tree-sync.sh`, `bin/lint-svg.sh`, `languages/*.sh` | 5 | `agent-tools check svg`, `check tree`, and the language checks |
| `hooks/vcs-guard.sh` | 1 | `agent-tools guard`, the Claude Code `PreToolUse` entrypoint |
| `hooks/stop-recap.sh`, `triage-loop-stop.sh`, `validate-tasklist.sh`, `check-local-credentials.sh`, `check-workroot-branch.sh` | 5 | `agent-tools hook <name>`. `.claude/settings.json` points each hook entry at the binary |
| `hooks/check-wiring.sh`, `bin/install.sh`, `bin/install-tasklist-hook.sh` | 3 | `agent-tools self-check` and `agent-tools install` |
| `git-hooks/pre-commit`, `pre-push`, `pre-pr`, `install.sh` | 4 | `agent-tools hook pre-commit`, `pre-push`, and `pre-pr`. The installer links `.git/hooks/pre-push` to the binary, and the binary reads its own name |
| `tools/worktree-fleet/**`, `bin/worktree-*.sh`, `bin/reap-stacks.sh`, `bin/stop-stack.sh`, `bin/refresh-main.sh`, `bin/headroom.sh`, `bin/heal-main.sh`, `bin/ward-table.sh`, `bin/find-triage-loop.sh` | 18 | `agent-tools worktree`, `stack`, `ward`, `headroom`, and `main refresh\|heal` |
| Every `*.test.sh` | about 60 | Go tests. A test of a script stays until its cutover |

Three rules follow from "no loose scripts":

| Rule | Detail |
|---|---|
| A call is `agent-tools <command>` | `CLAUDE.md`, skills, docs, hooks, and workflow steps call the binary. None names a script, `make`, or a task runner |
| Exit codes reach the caller | The binary exits with the code it means. No runner sits between the caller and the code |
| One bootstrap, no loose file | A machine needs the binary before it can run anything. A documented command downloads it, and `agent-tools self-update` does the rest. See [Distribution](#distribution) |

Until a family cuts over, its scripts stay and the docs name them. A doc names `agent-tools`
only for a command that ships.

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

### What phase 0 found

[Pull request 278](https://git.grey.ooo/Grey.ooo/agent-standards/pulls/278) holds phase 0.
The checkers were the cheap part. The scoper took most of the work, as the plan said. Vale's scoping holds rules
that no document states, and the oracle test found each one.

| Vale behaviour | How the port matches it |
|---|---|
| A code span reads as a run of asterisks, one for each rune | The scoper writes the same run. A rule can't match it, and the words around it keep their place |
| A bare address, and a link whose text is its address, read as asterisks | The same mask |
| The text of an image is a block of its own, and the summary leaves it out | The scoper emits a block of kind alt |
| An emphasis (one marker) after a code span loses its text, until a link, an image, or strong text ends the loss. Code inside the emphasis ends it too | A small state machine in the scoper. This is a quirk of Vale, and the port copies it so that the findings agree |
| Front matter values are text: the top-level strings only, with no sentence rules, and one finding for each matched text | A block of kind meta, and a dedup in `Lint` |
| The readability counts read paragraphs, list items, and quotes, and no heading, cell, or alt text | A summary string that the scoper builds |
| Raw HTML blocks are prose | `htmlblock.go` reads them with `golang.org/x/net/html` |
| The case converters of the capitalization rules never know an exception by its name, because Vale hands them the exceptions after it turns them into patterns | The port does the same |
| A finding shows its match with line breaks as spaces in the message, and with the line break in the match field | `flat()` for the message |

How well it matches:

| Corpus | Result |
|---|---|
| The Markdown of this repo, and four fixtures with 95 findings | Same findings. The test lists eight known differences |
| The counts under the readability scores, same corpus | Same on every file |
| 863 Markdown files of Go module docs, 37,841 findings | About 98 in 100 agree. The counts agree on 98 files in 100 |

The rest are cases where Vale drops a finding around inline markup, or puts one on a wrong line.
The port reports what the rule says. The test keeps a list of the known cases, and it fails when
a case appears or goes away without a change to the list.

Two things follow for the plan:

- Vale stays in CI as the oracle until the cutover of `lint`. The cutover must accept the
  known differences, or fix them in the port. A difference where the port finds more than Vale is
  safe to accept for a prose lint. A difference where it finds less needs a fix.
- The run time is 0.8 seconds for a 1,500 line file, and 0.4 for Vale. A PR body takes under
  a second.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 0 | The linter: `pkg/prose`, and an `agent-tools lint <file>` command. The CI job that runs Vale on the corpus. Built in pull request 278 | The corpus test shows no difference from Vale, except the cases that it lists |
| 1 | Core: `pkg/forge` with the Forgejo adapter, `pkg/forge/detect`, `pkg/api`, `pkg/auth`, `pkg/out`, `pkg/gate`, exit codes. The release job and the bootstrap command | The bootstrap command puts a working `agent-tools` on a clean machine, and `agent-tools pr status` matches the Bash output on a Forgejo remote |
| 2 | Reads on the Forgejo adapter: `pr-list`, `issue-list`, `issue-view`, `issue-timeline`, `statuses`, `ci-*`, `runners`, `protection`. Check each command on the GitHub API, and fix the Hosts column | A golden test passes for each. The Hosts column is final. The Bash scripts stay as the reference |
| 3 | Writes on the Forgejo adapter: `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `stopwatch`, `secret`, `workflow` | A test proves that a lint finding sends nothing |
| 4 | The GitHub adapter: the `gh api` transport, the login chain, the row mapping, and exit 70 | The same golden tests pass on a fake GitHub for every command that both hosts support |
| 5 | The cutover of the forge and lint groups, one pull request for each group: `lint` first, then `pr`, `issue`, `comment`, `label` and `milestone`, `ci` and `statuses`, and each other group. Each pull request changes the callers and deletes the scripts and their tests. See [Cutover without shims](#cutover-without-shims) | A search for the deleted script names finds nothing |
| 6 | `agent-tools watch`: `watch-pr` and `notify-on-failure`. Build and cutover in one pull request | The old test cases pass on the Go code, on both hosts, and no script of the pair stays |
| 7 | `agent-tools check`: the scripts of `scripts/`, `tools/svg`, `tools/git`, and `languages/` | Each check gives the same finding as its script on a fixed corpus |
| 8 | The doors: `agent-tools guard`, `agent-tools hook <name>`, and the git hook links. `.claude/settings.json` points at the binary | The guard test table passes on the Go code. A hook runs from a `.git/hooks` link |
| 9 | Fleet and setup: `worktree`, `stack`, `ward`, `headroom`, `install`, and `self-check` | The old test tables pass on the Go code, and no script of the family stays |
| 10 | The proposed extras: the MCP server, the Go import, and the PHP repo lint | Each has a test and calls the same core |
| 11 | Delete the shared libraries and the last Bash tests. Rewrite [Forgejo-Scripts.md](../Topics/Forgejo-Scripts.md) as the page for `agent-tools`. Rewrite `CLAUDE.md` and [the version control page](../Topics/VCS.md) so they name only `agent-tools` | The repo holds no loose script. A search for `.sh` finds only the workflow YAML |

Each phase is its own pull request, and phases 5 to 9 are many. Phase 0 comes first, because
the lint is the riskiest part. If the port can't match Vale, the rest of the plan can still
use `lint-prose.sh` from Go with `os/exec`. No phase leaves two ways to do one job for long. A
script and its Go command exist together only from the phase that builds the command until the
cutover of their group.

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
   release. A `VERSION` file can't work. One option: `self-check` compares the version of
   `agent-tools` with the commit of the submodule.
2. Decide how a project on GitHub installs a binary that a release on `git.grey.ooo` holds.
   One option: a mirror of the release on GitHub.
3. Decide if the Go project moves to its own repo. See [Own repository](#own-repository). If it
   moves, decide where the lint rules live. One option: the new repo takes the rules as a
   pinned copy of this repo. Another option: the rules move to the new repo, and this repo
   calls `agent-tools lint`.
4. Decide on the GitHub transport. The plan starts with `gh api`, which reuses the `gh` login.
   Direct HTTP with `gh auth token` needs no `gh` call per request.
5. Decide the final command names of the Check, Fleet, and Setup groups. The inventory is a
   first guess.
6. Decide which proposed doors to build: the MCP server and the Go import. The guard and the
   hooks follow from the rule of no loose scripts.
7. Decide on the phase split. Phases 2 and 3 could merge.
8. Decide if the PHP repo lint should use the Go linter later. That drops Vale as a developer tool too.
