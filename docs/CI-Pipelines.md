# Pipeline docs: How this repo checks a change

This page draws each CI pipeline of this repo and explains it. It follows the
[CI pipeline style guide](Topics/CI-Pipelines.md) and its template. That makes it the worked example
of that guide.

| Workflow | File | Starts on |
|---|---|---|
| [Main gate](#main-gate) | `.github/workflows/ci.yml` | A push to `main`, and a pull request to `main` |
| [Lint prose](#lint-prose) | `.github/workflows/lint-prose.yml` | A call from another workflow |
| [Lint tracker prose](#lint-tracker-prose) | `.github/workflows/lint-tracker-prose.yml` | A pull request event, and a pull request comment |
| [Hourly checks](#hourly-checks) | `.github/workflows/hourly-qc.yml` | An hourly schedule, and a manual run |

Forgejo Actions at `git.grey.ooo` runs all four. GitHub only mirrors the result.

## Main gate

### Main gate: Purpose

The main gate. It runs 21 independent checks on each pull request and each push to `main`. The
checks cover prose, Markdown, shell scripts, the Go tools, workflow files, and repo hygiene.

### Main gate: Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `push` | Branch `main` | A merge into `main` |
| `pull_request` | Base branch `main` | A person or a session that opens or updates a pull request |

### Main gate: Flow diagram

```mermaid
flowchart LR
  push["Push to main"]:::trigger --> jobs["21 checks, in parallel"]:::job
  pr["Pull request to main"]:::trigger --> jobs
  jobs -- every check green --> ok["Green status, PR can merge"]:::pass
  jobs -- any check red --> bad["Red status, PR blocked"]:::fail
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Main gate: Job graph

No job has a `needs` link. All 22 jobs start at once, so the graph has no edges. The groups
show the theme of each job.

```mermaid
flowchart TD
  subgraph Prose_and_docs["Prose and docs"]
    vale_ste100["ASD-STE100 (Vale)<br/>lint-prose.yml"]:::external
    markdownlint["Markdown structure"]:::job
    prose_baseline["Prose lint baseline"]:::job
    doc_paths["Doc link targets resolve"]:::job
    pipeline_docs["Pipeline docs match workflows"]:::job
    svg["SVG files are valid images"]:::job
    frontmatter["Skill/command frontmatter"]:::job
  end
  subgraph Scripts_and_tools["Scripts and tools"]
    shell_lint["ShellCheck"]:::job
    agent_tools["agent-tools (Go)"]:::job
    vcs_guard["VCS guard test table"]:::job
    installer["Installer"]:::job
    watch_pr["Pull request watcher"]:::job
    forgejo_scripts["Forgejo script pack"]:::job
    swatch_kit["Swatch kit"]:::job
    notify_on_failure["Failure issue reporter"]:::job
    tracker_prose["Tracker prose scripts"]:::job
  end
  subgraph Workflows_and_repo["Workflows and repo hygiene"]
    actionlint["actionlint"]:::job
    tree_sync["Tree in sync"]:::job
    commit_attribution["No AI-attribution trailers"]:::job
    changelog["Changelog and feature list"]:::job
    submodule_pin_direction["Submodule pins move forward"]:::job
    secrets_scan["Secret scan (gitleaks)"]:::job
  end
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
```

### Main gate: Jobs

Each job has no `needs` link. Every job runs on `ubuntu-latest`. A job with an image runs in
that container.

| Job id | Name | Image | What it does |
|---|---|---|---|
| `vale-ste100` | ASD-STE100 (Vale) | `php8.5-tools` | Calls `lint-prose.yml` in `full` mode with the baseline `.github/prose-baseline.txt`. Lints every doc and source comment. An old contraction in the baseline does not block |
| `markdownlint` | Markdown structure | `php8.5-tools` | Runs `npx --yes markdownlint-cli2` |
| `shell-lint` | ShellCheck | `php8.5-tools` | Runs `shellcheck` on each tracked shell script |
| `vcs-guard` | Guard test table | None | Runs `hooks/vcs-guard.test.sh` with a cached Vale |
| `installer` | Installer | None | Runs the install, hook, and script test tables. These include the stop hooks, and the check that stops a clearinghouse from asking. It also runs the room checker test and the question queue test. Ends with `bin/install.sh --check` |
| `swatch-kit` | Swatch kit | None | Adds Node 22 and a headless Chromium, then runs `tools/swatch/swatch.test.sh`. A skipped panel test fails the job |
| `agent-tools` | agent-tools (Go) | None | Runs `gofmt`, `go vet`, `go build`, and `go test` in `tools`, with Vale as the oracle |
| `actionlint` | actionlint | `php8.5-tools` | Lints `.github/workflows` and `templates/workflows` |
| `frontmatter` | Skill/command frontmatter | None | Runs `scripts/check-frontmatter.sh` |
| `svg` | SVG files are valid images | None | Tests the SVG lint, then lints each tracked SVG |
| `prose-baseline` | Prose lint baseline | `php8.5-tools` | Runs the test table of the prose baseline, and the test table of the full-hash skip |
| `forgejo-scripts` | Forgejo script pack | None | Runs the test table of each script in `tools/forgejo/`. That covers the checked git scripts (`vcs-git.test.sh`). It covers the staged prose gate of the commit script (`vcs-commit.test.sh`). It also covers the package script (`vcs-package.test.sh`), the tick-merge script (`vcs-tick-merge.test.sh`), and the scripts that run the binary (`vcs-bin-wrappers.test.sh`). A script that runs the binary has no test table of its own. The issue view script and the watch script lost their tables when they began to run the binary |
| `consumer-canary` | Consumer canary | None | Tests `tools/consumers/consumers-canary.sh`. Then installs the commit into three active consumers and runs both wiring checks. Needs the `GREYOOO_WRITE_PAT` secret to read private consumers |
| `notify-on-failure` | Failure issue reporter | None | Runs `tools/forgejo/notify-on-failure.test.sh` |
| `tracker-prose` | Tracker prose scripts | None | Runs `scripts/tracker-prose.test.sh` |
| `doc-paths` | Doc link targets resolve | None | Runs `scripts/check-doc-paths.sh`. This is the doc link check |
| `pipeline-docs` | Pipeline docs match workflows | None | Tests `scripts/check-pipeline-docs.sh`, then runs its `diff` mode. A pull request that changes a workflow must change its doc. A `renovate/` branch skips the `diff` step |
| `tree-sync` | Tree in sync | None | Runs `tools/git/lint-tree-sync.sh` |
| `commit-attribution` | No AI-attribution trailers | None | Runs `scripts/check-commit-attribution.sh origin/main HEAD` |
| `changelog` | Changelog and feature list | None | Tests `scripts/check-changelog.sh`, then runs it on a pull request. A consumer-facing change adds a file under `.changelog/`. A new skill gets a README row. The label `no-changelog` skips the entry rule |
| `submodule-pin-direction` | Submodule pins move forward | None | Runs `scripts/check-submodule-pin-direction.sh origin/main HEAD` |
| `secrets-scan` | Secret scan (gitleaks) | None | Runs `scripts/check-secrets.sh` with a cached gitleaks |

### Main gate: Steps

Four jobs have steps that a reader could overlook.

**`vcs-guard`, `agent-tools`: the Vale cache.** Both jobs need Vale 3.21.0. Each job restores
`~/.cache/ci-tools/vale` from the `actions/cache` key `vale-3.21.0-<os>-<arch>`. With no cache hit, the
job downloads the release with `curl` and five retries. It then adds the folder to the path.
The cache keeps a slow download off each run. Move the pin in both jobs and in `lint-prose.yml`
together.

**`agent-tools`: the oracle.** `go test ./...` runs with `REQUIRE_VALE=1`. The test
`TestOracle` compares the Go prose linter with real Vale. It has a list of known differences,
keyed by file and line, in `tools/agent-tools/pkg/prose/oracle_test.go`. A new doc can add a
difference and fail the job.

**`secrets-scan`: the gitleaks cache.** The job pins gitleaks 8.30.1. With no cache hit, it
downloads the tarball for the runner CPU, checks its checksum with the release list, and unpacks it. It runs the binary in the job. A nested `docker run -v` mounted a path from the
host daemon, so gitleaks saw no repository.

**`commit-attribution`, `changelog`, `submodule-pin-direction`: full history.** Each job checks
out with `fetch-depth: 0` and fetches `origin/main`. Each script compares the branch with
`main`. A shallow clone has no `main` to compare.

**`changelog`: the label.** The job reads the pull request labels from the event. A label added
after the run starts no new run. Add the label `no-changelog`, then re-run the job.

### Main gate: Inputs

None. `ci.yml` takes no input. The `vale-ste100` job passes `mode: full` and `baseline: .github/prose-baseline.txt` to `lint-prose.yml`.

### Main gate: Secrets

None. The jobs use only the default job token that `actions/checkout` reads.

### Main gate: Outputs

| Output | Made by | Where it goes |
|---|---|---|
| One status for each job | Each job | The pull request checks list, and the commit status |
| Annotations on the prose findings | `vale-ste100` | The pull request files view |
| The Vale and gitleaks caches | `vcs-guard`, `agent-tools`, `secrets-scan` | The Forgejo runner cache |

### Main gate: Runners

| Label | Image | Pin |
|---|---|---|
| `ubuntu-latest` | The Forgejo runner default | The runner host sets it |
| `ubuntu-latest` | `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | The tag and the `sha256` digest in the job. Renovate moves the digest. The image holds Vale, alex, `shellcheck`, `actionlint`, PHP, and Node. See [Tooling.md](Topics/Tooling.md) |

### Main gate: Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `ASD-STE100 (Vale)` fails | A doc or comment breaks a prose rule | Run `php bin/lint-prose-quality.php --all --code --baseline .github/prose-baseline.txt`. Fix each finding |
| `agent-tools (Go)` fails in `TestOracle` | The Go linter and Vale differ on a new line | Make the line match, or add the difference to `oracle_test.go` |
| `Doc link targets resolve` fails | A link points at a file that does not exist | Run `./scripts/check-doc-paths.sh`. Fix the path |
| `Pipeline docs match workflows` fails | A pull request changes a workflow and changes no doc for it | Change the section and diagrams of that workflow in this file. Run `./scripts/check-pipeline-docs.sh diff origin/main HEAD`. A Renovate branch never fails here |
| `Markdown structure` fails | A heading or list breaks `markdownlint-cli2` | Run `npx --yes markdownlint-cli2` |
| `Tree in sync` fails | The working tree and the index disagree on a submodule or a symlink | Run `./tools/git/lint-tree-sync.sh`. It names the fix |
| No job starts | No runner took the run, or the event did not match | Check the runner list with `vcs runners list` |
| A download step fails | The release host is down or slow | Run the job again. The cache keeps later runs safe |

### Main gate: Local run

```bash
act -l
act pull_request -j markdownlint -j doc-paths -j frontmatter
```

Run `act` from the repo root. Name each job with `-j`. See `commands/ci-local.md`.

## Lint prose

### Lint prose: Purpose

A reusable workflow. It wraps `bin/lint-prose-quality.php`. A consuming project calls it
instead of copying its steps. This repo calls it from the `vale-ste100` job of CI.

### Lint prose: Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `workflow_call` | None | Another workflow, with `uses:` |

### Lint prose: Flow diagram

```mermaid
flowchart LR
  call["Call from another workflow"]:::trigger --> setup["Check out, show versions"]:::job
  setup -- mode is diff --> diff["Lint the lines a PR adds"]:::job
  setup -- mode is full --> full["Lint the whole tree"]:::job
  diff -- no finding --> ok["Green check"]:::pass
  full -- no finding --> ok
  diff -- finding --> bad["Red check, with annotations"]:::fail
  full -- finding --> bad
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Lint prose: Job graph

This pipeline has one job, so the graph shows its steps.

```mermaid
flowchart TD
  checkout["Check out, full history"]:::job --> submodule["Start the consumer submodule"]:::job
  submodule --> versions["Show the tool versions"]:::job
  versions --> fetch["Fetch main (diff mode)"]:::job
  fetch --> lint_diff["Lint added prose (diff mode)"]:::job
  versions --> lint_full["Lint every doc and comment (full mode)"]:::job
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
```

Each step has an `if:` guard. The submodule step runs when a caller gives `submodule-path`. The fetch
and diff steps run in `diff` mode. The last step runs in `full` mode.

### Lint prose: Jobs

| Job id | Name | Image | What it does |
|---|---|---|---|
| `lint-prose` | ASD-STE100 (Vale) | `php8.5-tools` | Runs the prose linter in the mode the caller picks |

### Lint prose: Steps

1. Check out with `fetch-depth: 0`. Diff mode needs the history.
2. Start the consumer's submodule, only when a caller gives `submodule-path`. A consumer's
   `bin/lint-prose-quality.php` and `.vale.ini` are symlinks into that path. `actions/checkout`
   does not start submodules, so without this step both links dangle. The step starts one path
   only. Other submodules of the consumer can be private.
3. Print the PHP, Vale, and alex versions.
4. In `diff` mode, fetch `main`. Run the linter with `--base` and `--code --annotate`. The
   `--code` flag reads the comment lines too.
5. In `full` mode, run `--all --code --annotate`. With a `baseline`, the run adds
   `--baseline <path>`, and the findings in that file do not block.

### Lint prose: Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| `mode` | string | `diff` | `diff` lints the lines a PR adds. `full` lints the whole tree |
| `base` | string | Empty | The ref for diff mode. Empty lets the script pick |
| `submodule-path` | string | Empty | A consumer's path for this repo's submodule. Empty skips the step |
| `baseline` | string | Empty | Full mode only. A baseline file of known findings |

The job also sets `ALEX_ROOT=/opt/alex`. Without it the script skips alex with a warning, and
CI loses the inclusive-language check. The script uses lexi when `LEXI_BIN` names it, or when it
sits on `PATH`. Set `ALEX_ENGINE=alex` to force alex.

### Lint prose: Secrets

None.

### Lint prose: Outputs

| Output | Made by | Where it goes |
|---|---|---|
| Annotations on each finding | `lint-prose` | The pull request files view |
| A pass or fail status | `lint-prose` | The caller's job status |

### Lint prose: Runners

| Label | Image | Pin |
|---|---|---|
| `ubuntu-latest` | `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | The tag and the `sha256` digest in the job. The image pins Vale. [Tooling.md](Topics/Tooling.md) says how to move it |

### Lint prose: Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `Could not open input file` | A consumer left `submodule-path` empty, so the symlinks dangle | Set `submodule-path` |
| A pass in diff mode, then a red `main` | The diff run missed a comment fault | The diff run uses `--code`. Check that the caller did not drop it |
| alex skipped with a warning | `ALEX_ROOT` is missing | Set `ALEX_ROOT` to the folder that holds `node_modules/` |

### Lint prose: Local run

```bash
php bin/lint-prose-quality.php --all --code
php bin/lint-prose-quality.php --base origin/main --code
```

## Lint tracker prose

### Lint tracker prose: Purpose

It checks the text of a pull request body and of a comment after someone posts it. It applies
the ASD-STE100 rules and the ban on AI-attribution lines. It catches text that skipped the
local check. Branch protection on `main` requires this check.

### Lint tracker prose: Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `pull_request_target` | `opened`, `edited`, `reopened`, `synchronize` | A person or a session that opens, edits, or pushes to a pull request |
| `issue_comment` | `created`, `edited` | Anyone who writes a comment, and this workflow's own flag comment |

### Lint tracker prose: Flow diagram

```mermaid
flowchart LR
  pr["Pull request event"]:::trigger --> run["Lint job"]:::gate
  cm["Comment event"]:::trigger --> run
  run -- Renovate branch --> skip["Skipped, exempt"]:::pass
  run -- flag or claim comment --> skip
  run -- clean text --> clear["Flag comment deleted"]:::pass
  run -- finding --> flag["Flag comment posted or edited"]:::fail
  flag --> red["Run fails, red status"]:::fail
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Lint tracker prose: Job graph

This pipeline has one job, so the graph shows its steps.

```mermaid
flowchart TD
  checkout["Check out"]:::job --> version["Show the Vale version"]:::job
  version --> extract["Extract the body and the target"]:::job
  extract -- has a body --> renovate["Skip Renovate PRs"]:::job
  extract -- no body --> done["Nothing to check"]:::job
  renovate --> identity["Skip flag comments and claim lines"]:::job
  identity -- claim line --> clearclaim["Clear the flag on a claim line"]:::job
  identity -- other text --> lint["Lint it"]:::job
  lint --> flag["Flag violations"]:::external
  flag --> prune["Prune flags on deleted comments"]:::external
  prune --> fail["Fail the run on a finding"]:::job
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
```

The `external` nodes call the Forgejo API through `scripts/tracker-prose-flag.sh`.

### Lint tracker prose: Jobs

| Job id | Name | Image | What it does |
|---|---|---|---|
| `lint-tracker-prose` | Lint PR/comment prose (ASD-STE100 + attribution) | `php8.5-tools` | Lints the text and keeps one flag comment for it |

### Lint tracker prose: Steps

1. **Read the event.** Read the body from the event file with `jq`. Pick the target: `pr`, or
   `comment-<id>`. Stop when the event has no body.
2. **Skip Renovate PRs.** A `renovate/` branch is exempt, because this repo can not edit
   Renovate's text. A comment event has no branch, so the step reads the PR from the API.
3. **Skip flag comments and claim lines.** `scripts/tracker-prose-skip.sh` returns `flag` for
   a comment that holds the flag marker. Without this skip, a flag comment would flag itself
   forever. It returns `claim` for a comment that starts with the claim prefix of
   the [claim rule](Topics/VCS.md#claiming-work-in-flight). A claim line is not a sentence.
4. **Clear the flag on a claim line.** An old flag on a claim line goes away on an edit.
5. **Lint it.** Read the current body from the API, not from the event. Lint it with
   `bin/lint-prose.sh`. Check attribution with `scripts/check-text-attribution.sh`. Read the
   body again. When it changed, lint the new text, up to five passes. A queued run for old text
   can finish last, so the last run to finish must report on the current text.
6. **Flag violations.** With no finding, delete the flag. With a finding, post the flag, or
   edit it in place. One flag exists for each text. It has a hidden marker line.
7. **Prune flags.** Forgejo sends no event when someone deletes a comment. This step deletes
   each flag whose target comment no longer exists.
8. **Fail the run.** A blocking finding fails the run. The status then blocks the merge.

### Lint tracker prose: Inputs

None. The workflow reads the event file.

### Lint tracker prose: Secrets

| Secret | Used by | What it permits |
|---|---|---|
| `GREYOOO_WRITE_PAT` | Steps 4, 6, and 7 | Posts, edits, and deletes flag comments. It is an org secret |
| `github.token` | Steps 2 and 5 | Reads the PR and the current body |

With no `GREYOOO_WRITE_PAT`, the lint still runs. The flag steps skip. The run shows the
result in its log, but posts no comment.

### Lint tracker prose: Outputs

| Output | Made by | Where it goes |
|---|---|---|
| One flag comment for each failing text | Step 6 | The pull request page |
| A pass or fail status | Step 8 | The required check on `main` |
| The lint log | Step 5 | The job log |

### Lint tracker prose: Runners

| Label | Image | Pin |
|---|---|---|
| `ubuntu-latest` | `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | The tag and the `sha256` digest in the job. The image holds Vale, `jq`, and `curl`. See [Tooling.md](Topics/Tooling.md) |

### Lint tracker prose: Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| A flag comment keeps growing | Each failing run once posted a new flag | The upsert step edits one flag now. Delete an old marker-less flag by hand |
| A flag stays after someone deletes its comment | Forgejo sends no delete event | The next event on that issue prunes it |
| A flag comment flags itself | The marker skip is missing | Keep the skip step, and the marker in each flag |
| A flag call fails with 401 or 403 | `GREYOOO_WRITE_PAT` lacks comment permission | Use a repo-level `FORGEJO_TOKEN` instead |
| A stale status | A late run for old text finished last | Step 5 reads the body again, so it should not happen. Edit the body to start a new run |

### Lint tracker prose: Local run

Lint the text of a body or a comment with a scratch file:

```bash
php bin/lint-prose-quality.php --file <path>
./bin/lint-prose.sh <path>
./scripts/check-text-attribution.sh <path>
```

Run the script tests with `./scripts/tracker-prose.test.sh`. `act` can not replay the two event
types well, so the scripts are the local check.

## Hourly checks

### Hourly checks: Purpose

The hourly checklist for a quiet repo. A session-start hook can not run it, because a repo can sit
idle for days. The cron trigger runs `bin/hourly-qc.sh` on the hour. The script reads state and
runs no test suite. A red or conflicted pull request shows in the log, and the run passes. The
log also names each consumer that the run cannot read. That line passes too. Each other finding,
and each failed call, fails the run, and the failure notice opens one issue. For each consumer
that lacks the restamp job, a second step opens one pull request in it.

### Hourly checks: Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `schedule` | Cron `7 * * * *` | The Forgejo scheduler, at minute 7 of each hour |
| `workflow_dispatch` | None | A person, from the Actions tab |

### Hourly checks: Flow diagram

```mermaid
flowchart LR
  cron["Hourly schedule"]:::trigger --> checks["Five state checks"]:::job
  manual["Manual run"]:::trigger --> checks
  checks -- "no finding, or only pull request and unreadable findings" --> ok["Green run, no issue"]:::pass
  checks -- "other finding or failed call" --> bad["Red run"]:::fail
  bad --> issue["One failure issue"]:::external
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Hourly checks: Job graph

This pipeline has one job, so the graph shows its steps.

```mermaid
flowchart TD
  checkout["Check out"]:::job --> run["Run bin/hourly-qc.sh"]:::job
  run --> repair["Open repair pull requests<br/>on main only"]:::job
  repair --> notify["Report the result<br/>actions/notify-on-failure"]:::external
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
```

The repair step and the report step have `if: always()`. They run after a red step too.

### Hourly checks: Jobs

| Job id | Name | Image | What it does |
|---|---|---|---|
| `hourly-qc` | Hourly QC | `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | Runs the five state checks, then reports the result to the tracker. The image holds the `vcs` binary that the scripts call |

### Hourly checks: Steps

1. Check out the repo.
2. Run `bin/hourly-qc.sh` with `FORGEJO_TOOL=curl`. The script checks the newest run on `main`,
   each open pull request, the CI runners, stale checklist locks, and the consumers in the
   registry. The step keeps the exit
   code and writes the findings to `hourly-findings.txt`.
3. On `main`, run `tools/consumers/consumers-repair.sh hourly-findings.txt`. It opens one pull
   request in each consumer with a gap, and adds one line for each to the findings. See
   [Consumers.md](Topics/Consumers.md#give-a-consumer-the-restamp-job).
4. Run `actions/notify-on-failure` with the job status. It opens an issue on a failure, adds a
   comment while the failure lasts, and closes the issue when a run passes.

### Hourly checks: Inputs

None. A manual run takes no input.

### Hourly checks: Secrets

| Secret | Used by | What it lets the job do |
|---|---|---|
| The job token | `hourly-qc` | Read the repo and write issues, as `permissions` sets |
| `CONSUMER_READ_TOKEN` | `hourly-qc` | Read each consumer. Without it, the run names each one as unreadable |
| `CONSUMER_FIX_TOKEN` | `hourly-qc` | Write a branch and open a pull request in a consumer. Without it, no pull request opens |

### Hourly checks: Outputs

| Output | Made by | Where it goes |
|---|---|---|
| `hourly-findings.txt` | `hourly-qc` | The failure issue body |
| One failure issue | `actions/notify-on-failure` | The issue tracker |
| A pass or fail status | `hourly-qc` | The run list |

### Hourly checks: Runners

| Label | Image | Pin |
|---|---|---|
| `ubuntu-latest` | The Forgejo runner default | The runner host sets it |

### Hourly checks: Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| A red run with a `main` finding | The newest run on `main` failed | Fix `main`. See [Checklists.md](Topics/Checklists.md) |
| A red run with a runner finding | No runner is active or idle | Check `vcs runners list` |
| A red run with a lock finding | A checklist crashed and left its lock | Clear the lock in the state file |
| No run at the hour | The scheduler skipped it, or no runner took it | Start a manual run from the Actions tab |
| A `consumer-repair` line with `can't write` | The user of the token has no write access to that consumer | Give the user write access, or add the files by hand |
| A consumer gap stays red with `a person closed` | A person declined the pull request | Reopen it, or add the files by hand |

### Hourly checks: Local run

```bash
bin/hourly-qc.sh --repo Grey.ooo/agent-standards
```

The script reads state only, so a local run is safe.
