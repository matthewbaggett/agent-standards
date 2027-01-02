# Grey.ooo agent-standards

This is the shared Claude Code working agreement for Grey.ooo projects. It sets the answering
style, the git and Version Control System (VCS) ground rules, and the slash commands that
enforce them. It also offers optional, layered language, and framework conventions. This repo
took it from `someones.computer`, Printshop, and Interchange. Each repo stays coherent this way,
instead of drifting from separate copies.

## Layering

There are three layers. A project imports only the layers that apply to it:

| Layer | Path | Applies to |
|---|---|---|
| Universal | `CLAUDE.md`, `docs/Topics/*.md`, `commands/*.md`, `skills/*/SKILL.md`, `tools/vale/`, `tools/git/`, `actions/` | Every project, any language |
| Language | `languages/<lang>/CLAUDE.md` (+ topic docs) | Every project in that language |
| Framework | `frameworks/<name>/CLAUDE.md` (+ topic docs) | Every project on that framework |

Only `languages/php/`, `languages/go/`, and `frameworks/symfony/` exist today. This repo has
audited only those three so far.
Add a new layer the same way. Give it a `CLAUDE.md` entry point. Include only facts confirmed
across **two or more repos**. A single project's quirk belongs in that project's own
`docs/Topics/`, not here. See [Documentation-Conventions.md](docs/Topics/Documentation-Conventions.md).

## What is in here

| Path | Purpose |
|---|---|
| `CLAUDE.md` | Portable "Answering style" and "Documentation style" sections, a Forgejo-not-GitHub callout, and a tooling callout. It also has the two "show it" rules (a task list for progress, a rendered picture for state). It adds the "seeing changes through" habits too: watch continuous integration (CI) to green, and run the app. `@`-import this into a project's root `CLAUDE.md`. |
| `docs/Topics/VCS.md` | Full git and VCS working agreement: branching, commits, pull requests (PRs), CI, and Work In Progress (WIP) rules. `@`-import this from a project's own `docs/Topics/VCS.md` reference, or point straight at this copy. |
| `docs/Topics/Controlled-Scripts.md` | Every controlled-access command: the checked git commands (`vcs git commit`, `vcs git push`, `vcs git branch`, `vcs git merge`, and `vcs git rebase`) and the tracker commands. For each one it names what the command replaces, which checks it runs, and how a project wires it. It also says how the commands find the host from the `origin` address. |
| `docs/Topics/Vcs-Binary.md` | Where the `vcs` repo and its releases are, and how every project gets the binary through mise and hk. A `SessionStart` hook, `hooks/vcs-awareness.sh`, teaches each session `vcs`, and says how to install it when it is missing. |
| `docs/Topics/ASD-STE100.md` | ASD-STE100 Simplified Technical English rules for `CLAUDE.md` and `docs/**` prose: writing rules, a word-substitution table, and worked examples. The root `CLAUDE.md`'s "Documentation style" section requires this file. It is not optional, unlike the two rows below. |
| `docs/Topics/Prose-Primer.md` | The one-page form of `ASD-STE100.md` and `Prose-Quality.md`. A session reads it before it writes. It holds the habits that pass the checks, the readability limits, and the words the checks replace. It also gives the command that checks a draft. The root `CLAUDE.md`'s "Documentation style" section points at it first. It is not optional. |
| `docs/Topics/Prose-Quality.md` | Project-specific rules layered on top of ASD-STE100. These aim at prose that reads like a quality human-written product, not generated text. The em-dash and en-dash ban is the first rule. This file shares the same required scope as `ASD-STE100.md`. |
| `docs/Topics/Documentation-Conventions.md` | The `docs/Topics/` plus `Errata.md` plus `Plans/` plus `Issues/` documentation structure. **Optional.** Adopt it only if the project organises docs this way. |
| `docs/Topics/Claude-in-CI.md` | Principles for running Claude headlessly and unattended inside a CI pipeline: kill switches, credential scoping, evidence verification, fail-closed trust gates, and harness testing. **Optional.** It matters only if the project builds or runs that kind of automation. Interactive Claude Code use needs none of it. |
| `docs/Topics/Tooling.md` | Prefer `docker run` for one-off tooling over local installs. Never extend a project's own `docker-compose.yml` just to get a tool. `@`-import this from a project's own `docs/Topics/Tooling.md` reference, or point straight at this copy. |
| `docs/Topics/Workflow-Failure-Issues.md` | A scheduled or unattended workflow that fails must open an issue. It gives the snippet that adds the `notify-on-failure` action to a workflow, and the Forgejo facts the live test found. |
| `docs/Topics/Electronics-PCB.md` | Rules for a project with a circuit board: shared facts, parts, footprints, cables, layout, and the checks before an order. Each rule has the fault that taught it. Optional. No rule has proof from hardware. |
| `docs/Topics/Enclosures.md` | Rules for a printed case: the model, the sliced file, the printer, test coupons, and pictures. Each rule has a proof word. Optional. |
| `docs/Topics/Blender.md` | Rules for work on a Blender scene: commit each version before you change it. Optional. |
| `docs/Topics/Team-Work.md` | How lead and junior sessions split, check, hand over, and merge work, with approvals, shared heavy machines, and solved problems. Optional. |
| `docs/Topics/Tool-Names.md` | The full name of each desktop-app tool, such as `mcp__ccd_turn__update_plan`. A short name fails with `No such tool available`. Also how to load a deferred tool with `ToolSearch`. |
| `docs/Topics/TaskList.md` | Task-list mechanics: which tool runs, and the `.claude/settings.json` `env` and `hooks` wiring that turns it on and checks it. `CLAUDE.md`'s "Showing progress" section sets the practice. See [Task-list convention](#task-list-convention-optional). |
| `hooks/validate-tasklist.sh` | `PreToolUse` hook for `TodoWrite`. Rejects a malformed item, or more than one `in_progress` item at a time. Symlink it, the same pattern as `hooks/stop-recap.sh`. |
| `hooks/remind-tasklist.sh` | `PostToolUse` hook for every tool. After 12 tool calls with no change to the task list, it adds one reminder to the agent's context. It never blocks. Symlink it beside `validate-tasklist.sh`. |
| `hooks/tasklist-hooks.settings.json` | The canonical `env` and `hooks` fragment for the task-list convention. `.claude/settings.json` has no include mechanism, so `bin/install-tasklist-hook.sh` merges it into a project's own copy instead. |
| `bin/install-tasklist-hook.sh` | Symlinks `hooks/validate-tasklist.sh` and `hooks/remind-tasklist.sh`, and merges `hooks/tasklist-hooks.settings.json` into the project's `.claude/settings.json`. Safe to run again. |
| `commands/audit-docs.md` | `/audit-docs`: compares docs with the codebase to find drift. Fully generic. |
| `commands/vcs-check.md` | `/vcs-check`: checks branch naming, then runs whatever quality gate the *consuming project's own* `CLAUDE.md` documents. Generic by design. See [Requirements on the consuming project](#requirements-on-the-consuming-project). |
| `commands/ci-local.md` | `/ci-local`: reproduces the project's CI/CD pipeline locally through `act` (Forgejo Actions semantics, not GitHub's). Generic by design, with the same requirement. |
| `commands/file-an-issue.md` | `/file-an-issue`: a thin pointer to the `file-an-issue` skill. This project's client resolves typed `/name` invocations in `commands/`, not `skills/`, so the pointer exists. |
| `tools/vale/` | Enforces the writing standard from [docs/Topics/ASD-STE100.md](docs/Topics/ASD-STE100.md) with [Vale](https://vale.sh). It has `lint-prose-quality.php` and `lint-prose.sh` (both symlink into the project's `bin/`) and `vale.ini` (symlink into the project root as `.vale.ini`). See [Prose-style linting with Vale](#prose-style-linting-with-vale-optional). `lint-prose-quality.php` checks tracked files (`--code` widens it to source-code comments). `lint-prose.sh` checks text with no file yet, such as a draft issue body, a PR body, or a comment. A project symlinks all three and keeps no copy of any of them. `styles/ASD-STE100/` holds the project's own words-to-avoid and no-semicolons rules. `styles/{Microsoft,Readability}/` vendor two unmodified, permissively licensed community packages as extra coverage. Every finding from them blocks the build, the same as `Microsoft.Dashes` (which bans the em dash and the en dash). Read `lint-prose-quality.php`'s own docblock and [Prose-Quality.md](docs/Topics/Prose-Quality.md) for why. Nothing under `styles/` needs copying or symlinking, because `vale.ini` points straight into this submodule. |
| `tools/git/lint-tree-sync.sh` | Fails when a submodule's checkout is not the gitlink in the index, or when a tracked symlink dangles. It names the fix for each path. Symlink it into the project's `bin/` and run it from the git hooks and CI. See [Tree-sync check](#tree-sync-check-recommended). Fully generic. Needs only `git`. |
| `tools/svg/` | `lint-svg.sh` checks that each tracked SVG file is an image a browser can show: well-formed XML, an `<svg>` root in the SVG namespace, and a `viewBox`. Symlink it into the project's `bin/`. `lint-svg.test.sh` is its test table. See [Vector image lint](#vector-image-lint-recommended). |
| `tools/swatch/` | Asks the user a design question as a working page. `serve.py` serves the swatch folder on `127.0.0.1`, reloads a changed page, and writes one JSON file on each `SAVE`. `decide.js` is the answer panel, `set.html` lists a set of swatches, and `template.html` is the start of a swatch. `swatch.test.sh` runs their tests. Run it from the submodule. A consumer links nothing. See [Swatches.md](docs/Topics/Swatches.md). Needs Python 3, and Node for the test. |
| `tools/consumers/` | `consumers-scan.sh` finds each repo on the Forgejo host that imports this repo as a submodule, and writes `docs/consumers/registry.tsv`. `consumers-sweep.sh` reads the registry and reports, for each consumer, the pin, how far it lags, the stamp, the missing hook symlinks, the wiring files, and the count of own copies. It clones nothing. `consumers.test.sh` is the test table. This repo runs them. A consumer does not link them. See [Consumers.md](docs/Topics/Consumers.md). |
| `tools/clone-address.sh`, `tools/clone-address.test.sh` | Prints the clone address of a repo on the Forgejo host. It prints the SSH address when `ssh -T git@<host>` works, and the HTTPS address when it does not. The second file is its test table. `tools/preflight.test.sh` runs it. Needs `bash`. |
| `tools/preflight.sh`, `tools/preflight.test.sh` | Lists each missing tool of `tools/forgejo/` (`jq`, `fj`, `tea`) with the install command for the host. It warns when `fj` and `tea` both hold no login. On a host with `vcs`, it checks `jq` only. It prints nothing when the tools are fine. `hooks/check-wiring.sh` runs it at session start. The second file is its test table. See [Forgejo-Scripts.md](docs/Topics/Forgejo-Scripts.md#preflight-check-the-tools-before-the-first-script). Needs `bash`. |
| `tools/forgejo/` | Six old scripts, each with a `vcs` verb to run in its place: `vcs-board.sh`, `vcs-session.sh`, `vcs-attach.sh`, `vcs-heal-label.sh`, `vcs-tick-merge.sh`, and `vcs-feedback.sh`. The project removed every other `vcs-*.sh` and `forgejo-*.sh` wrapper. Run `vcs <noun> <verb>` for those. See [Vcs-Binary.md](docs/Topics/Vcs-Binary.md#removed-scripts) and [Forgejo-Scripts.md](docs/Topics/Forgejo-Scripts.md). `vcs-lib.sh` is the lib of the stay scripts. `notify-on-failure.sh` opens, updates, or closes a workflow's failure issue. `notify-on-failure.test.sh` is its test table. |
| `actions/` | Composite actions a workflow calls from the submodule path, such as `uses: ./.claude/agent-standards/actions/notify-on-failure`. The checkout needs `submodules: true`. See [Workflow-Failure-Issues.md](docs/Topics/Workflow-Failure-Issues.md). |
| `.github/workflows/lint-prose.yml` | A reusable (`workflow_call`) wrapper around `bin/lint-prose-quality.php`, with `mode: diff` (PR-scoped, for a consuming project that wants a cheaper check) or `mode: full` (whole tree, `--all --code`, what this repo's own `ci.yml` uses). A consuming project calls it instead of copying its steps. See [Prose-style linting with Vale](#prose-style-linting-with-vale-optional). |
| `.github/workflows/lint-tracker-prose.yml` | Runs `bin/lint-prose.sh` and `scripts/check-text-attribution.sh` on a PR body or comment *after* someone posts it (`pull_request_target`, `issue_comment`). It flags a blocking result with one reply comment for each PR body or comment. `scripts/tracker-prose-flag.sh` edits that flag when the findings change, and deletes it when the text passes. It lints the current body from the API, not the event payload, so a late run for old text cannot report a wrong status. It skips a comment that holds the flag marker, so a flag comment cannot trigger a second pass on itself. It skips a claim line too, and it deletes the flag of a deleted comment on the next run. See [Which comments the tracker check skips](#which-comments-the-tracker-check-skips-and-which-flags-it-clears). This is a reference implementation to copy, not a reusable workflow. It needs its own `on:` triggers per repo, and a token secret with comment permission to post the flag comment. This repo uses the org-level `GREYOOO_WRITE_PAT`. A project without an equivalent org secret needs its own repo-level one. See the workflow's own header comment. |
| `actions/ui-screenshots`, `scripts/check-pr-screenshots.sh`, `templates/workflows/ui-screenshots.yml` | Fails a pull request, draft or not, that changes UI files and shows no screenshot or swatch. `.ui-paths` names the UI files. A change that nobody can see needs the line `No visual change: <why>`. `templates/workflows/pr-body-rules.yml` runs the same check for a Symfony app, with `templates/` and `assets/` as the default paths. It also runs `check-text-attribution.sh` on the body. See [UI-Screenshot-Gate.md](docs/Topics/UI-Screenshot-Gate.md). Tests: `scripts/check-pr-screenshots.test.sh`, `scripts/pr-ui-gate.test.sh`. |
| `scripts/*.sh` | Small, single-purpose checks this repo's own CI runs on itself. See [This repo's own build checks](#this-repos-own-build-checks-dogfooding) below. Each script is generic enough to copy into a consuming project's own pipeline. None are agent-standards-specific. |
| `.github/workflows/ci.yml`, `.github/actionlint.yaml` | This repo's own `act`-reproducible CI, described below. This is a reference pipeline to copy and adapt. A consuming project does not import it directly the way it imports `CLAUDE.md` or `commands/`. |
| `hooks/run-late-checklists.sh` | `SessionStart` hook: reads the last-run time of each checklist cadence from the state file. For each overdue cadence it takes a lock and starts `claude -p "/<cadence>-qc"` in the background. It never blocks the session. See [Checklists.md](docs/Topics/Checklists.md). Test: `hooks/run-late-checklists.test.sh`. Needs `git`. |
| `hooks/stop-recap.sh` | `Stop` hook: enforces the "Answering style" section. It blocks the first attempt to end a turn, with an instruction to give a clean, concise recap. It skips a turn that `/triage-loop` started, because `hooks/triage-loop-stop.sh` checks that report. Test: `hooks/stop-recap.test.sh`. Needs only `jq`. |
| `bin/install.sh`, `bin/install.test.sh`, `templates/wiring.settings.json` | The installer for the recommended baseline. It links the three hooks, copies `check-wiring.sh`, merges the settings fragments, and writes a stamp of the submodule commit. `--check` lists each difference and changes nothing. The second file is its test. See [Install and update](#install-and-update). Needs `jq`. |
| `hooks/check-open-guesses.sh` | `Stop` hook: reads the recent transcript and holds a turn once while a guess or an unchecked fact has no answer. See [Open-Guesses.md](docs/Topics/Open-Guesses.md). Test: `hooks/check-open-guesses.test.sh`. Needs only `jq`. |
| `hooks/clearinghouse-no-ask.sh` | `PreToolUse` hook: refuses each tool call that puts a question to the user from a session whose title ends `: clearinghouse`. See [A clearinghouse never stops to ask](CLAUDE.md#a-clearinghouse-never-stops-to-ask). Test: `hooks/clearinghouse-no-ask.test.sh`. Needs only `jq`. |
| `hooks/check-wiring.sh` | `SessionStart` hook: checks that this submodule has content, that the project's symlinks into it resolve, and that `bin/install.sh --check` finds no difference. An empty submodule breaks the first two without any error message. **Copy it into the project. Do not symlink it.** `bin/install.sh` keeps the copy current. See [Session-start wiring check](#session-start-wiring-check-recommended). A project can opt in to automatic updates, see [Automatic updates](#automatic-updates-opt-in-off-by-default). At session start it also lists, in one numbered list, a broken `.git`, a missing `jq`, and the faults of `tools/preflight.sh`. Fully generic. No dependencies. |
| `hooks/check-workroot-branch.sh` | `SessionStart` hook: warns when the main checkout (not a worktree) has drifted off its default branch. Every `git worktree add` in the project forks from whatever that checkout currently has checked out. Symlink it. See [Session-start workroot-branch check](#session-start-workroot-branch-check-recommended). Fully generic. No dependencies. |
| `tools/worktree-fleet/` | `WorktreeCreate`/`WorktreeRemove`/`SessionStart`/`SessionEnd` hooks. They create, tear down, and reap a per-task worktree's own dev stack and port claim. See [Worktree-Fleet.md](docs/Topics/Worktree-Fleet.md). A reference implementation from a PHP/Symfony + Docker Compose project, not a drop-in. Copy it, then work through its own "Before you adapt this" checklist. |
| `git-hooks/` | Advisory real git hooks. `pre-commit` checks for conflict markers, a branch-discipline reminder, and a large-file nudge. `pre-push` runs the prose lint, markdownlint, ShellCheck, and the attribution check on the exact range it is pushing, plus a branch-naming reminder. `pre-pr` prompts for a PR title and body and lints both with `bin/lint-prose.sh`. Git has no PR event, so a person or a session runs `pre-pr` by hand. Installing them is opt-in for the user: run `git-hooks/install.sh` once. A session never installs them, but it must run `pre-push` and `pre-pr` by hand. It does this with the hooks off, too. See [VCS.md, *Suggested git hooks*](docs/Topics/VCS.md#suggested-git-hooks-opt-in). |
| `hooks/vcs-guard.sh`, `hooks/vcs-guard.test.sh` | `PreToolUse` hook for `Bash`: refuses `gh`, a force-push, `--no-verify`, a commit on `main` or a nonconforming branch, an AI-attribution line, and ASD-STE100 faults in commit, `tea`, and `fj` text. It also refuses a direct `tea` or `fj` write to an issue or a pull request. Each refusal names the script to use. It lints the text of each call to a `forgejo-*.sh` write script, and skips that lint for a comment of one exact claim line. It also refuses a `git commit` or `git push` while `check-wiring.sh --ci` finds a fault. It refuses a `git commit` that shares a Bash command with another step. It refuses a bare `git commit`, `git push`, `git merge`, `git rebase`, or `git branch` write, and names the `vcs-*.sh` script to use. `AGENT_STANDARDS_BARE_GIT=allow` turns that last refusal off. Symlink it. The second file is its test table. See [Version control guard hook](#version-control-guard-hook-recommended). Needs `jq` and `perl`. |
| `hooks/check-local-credentials.sh` | `SessionStart` hook: warns when a worktree's `.claude/settings.local.json` holds a credential. It names the file and never prints the value. Symlink it. See [Session-start credential check](#session-start-credential-check-recommended). |
| `hooks/mcp-write-guard.sh`, `hooks/mcp-write-guard.test.sh` | `PreToolUse` hook for the tools of a Forgejo or Gitea server that speaks the Model Context Protocol (MCP), on the `mcp__.*` matcher. `vcs-guard.sh` reads only `Bash`, so an MCP write never reached it. This hook refuses an AI-attribution line in any string of the call. It also refuses an MCP write to an issue, a pull request, a comment, a label, a milestone, or a time entry, and names the `forgejo-*.sh` script to use. A read passes. Symlink it. The second file is its test table. Needs `jq`. |
| `templates/vcs-guard.settings.json` | The `permissions.deny` list and the hook registrations for the guard hooks in the earlier rows. Merge it into a project's `.claude/settings.json`. |
| `docs/Topics/CI-Pipelines.md` | The style guide for a CI pipeline doc. Each project keeps one doc for each pipeline, with a flow diagram and a job graph in Mermaid. [docs/CI-Pipelines.md](docs/CI-Pipelines.md) is this repo's own, as the worked example. |
| `templates/ci-pipeline-doc.md` | The copy-ready template for a CI pipeline doc. The `/ci-pipeline-docs` skill fills it from the workflow files. |
| `scripts/check-pipeline-docs.sh`, `scripts/check-pipeline-docs.test.sh` | The pipeline doc check. `diff` fails a change that touches a workflow and no doc for it. `drift` lists each workflow whose doc is missing or wrong. The installer links it into a project as `bin/check-pipeline-docs.sh`. The second file is its test. |
| `docs/Topics/Auto-Mode.md` | Where the auto mode classifier reads its rules, and a user `autoMode` template for `~/.claude/settings.json`. |
| `docs/Topics/Story-Boards.md` | Project boards on a Forgejo host. A milestone is the wave (when). A board is the story (what). It gives the column rules, who moves cards, the web routes (Forgejo has no projects API), and the `docs/story-boards.md` file each project keeps. `skills/issue-triage/story-board-check.js` is its check. |
| `docs/Topics/Parallel-Skills.md` | A project lists skills in `.claude/parallel-skills.conf`. The default is `triage-loop` and `pr-patrol`. A fresh session starts each one that has no live session, as its own session. A `SessionStart` hook gives the instruction, and Claude starts the sessions and stamps each start. |
| `docs/Topics/Meta-Project-Workteam.md` | How one meta session coordinates many repos. It holds the roles, the admission and merge-gate rules, the build host pin, and a failure log from the run of 2026-10-26. The `workteam` skill is its working procedure. Test: `scripts/workteam.test.sh`. |
| `docs/Topics/Shared-Test-Device.md` | Rules for a real device that sessions share over `ssh`. They cover a lock, a heat limit, the screen on, and a scratchpad for files. They also cover a baseline from the package, with a sha256 check before and after each run, and a red label on dev builds. **Optional.** It matters only if the project has such a device. |
| `docs/Topics/Dev-Session.md` | The room file, the roles, the grants, and the duties of the clearinghouse. It compares two projects that use it. Test: `bin/check-dev-session.test.sh`. |
| `commands/dev-session.md`, `commands/dev-session-stop.md`, `commands/status-of-the-room.md`, `commands/dev-task.md`, `commands/dev-merger.md`, `commands/dev-janitor.md`, `commands/dev-metatron.md`, `commands/dev-land-it.md`, `commands/dev-with-me.md` | Thin pointers to the nine skills, for the same reason as `/workteam`. |
| `commands/workteam.md` | `/workteam`: a thin pointer to the `workteam` skill, for the same reason as `/file-an-issue`. |
| `docs/Topics/Triage-Loop-Stalls.md` | Fifteen stalls that `/triage-loop auto` runs hit on 2026-10-04 and 2026-10-19. A stale install blocked every worker commit. A guard read the wrong tree. A nurse polled a PR instead of the worker. A nurse skipped idle PRs and asked about a stale claim. The page says what the sources prove, what only the run showed, and what the skill does now. |
| `commands/dead-code.md` | `/dead-code`: a thin pointer to the `dead-code` skill, for the same reason as `/file-an-issue`. |
| `skills/*/SKILL.md` | Eight skills: five Forgejo-tracker skills taken from `someones.computer`, plus `self-check`, `weekly-qc`, and `dead-code`. See [Skills](#skills) below for what each does and what it needs. `port-to-sw-agents` is the one exception. It stays here. See [Maintaining this repo](#maintaining-this-repo). |
| `languages/php/CLAUDE.md` | PHP-specific gotchas, plus the ParaTest and 100%-coverage quality-gate convention. It also sets the dead-code gate: `shipmonk/dead-code-detector` inside PHPStan, with a baseline. Also the shared `matthewbaggett/php*` base image's prod-tuned opcache footgun, confirmed independently in all three source repos. |
| `languages/php/bin/coverage-gate.php` | A vendored coverage gate. It reads a PHPUnit or ParaTest Clover XML report and fails below a threshold (100% by default). Symlink it into a consuming project's `bin/`, the same pattern as the slash commands. |
| `languages/go/CLAUDE.md` | The Go quality gate: `golangci-lint` v2 with `default: standard`, plus the dead-code gate (`unused`, `deadcode`, and `go mod tidy -diff`). The base config comes from the shared `.golangci.yaml` that the someones.computer Go repos keep in step. |
| `languages/go/bin/deadcode-gate.sh` | A vendored dead-code gate. It runs `deadcode`, compares the findings with `deadcode.baseline`, and fails on new dead code or a stale entry. Symlink it into a consuming project's `bin/`. |
| `frameworks/symfony/CLAUDE.md` | Symfony and API Platform-specific gotchas: the `lint:yaml` and `lint:twig` quality-gate additions (Twig only where the project renders it), and the `routes.yaml` prefix versus `uriTemplate` behaviour. |

### Skills

Unlike `commands/`, these are not all-or-nothing. Each one assumes something about how a
project runs, beyond the universal git, Forgejo, and Forgejo scripts baseline (`fj` or `tea`
under the scripts). Adopting one that does not
fit just produces a skill that stalls, or that asks for things the project does not have. Check
the "Needs" column before symlinking:

| Skill | Does | Needs |
|---|---|---|
| `resolve-pr-conflicts` | Sweeps open PRs for merge conflicts and stale-red CI on `main`. Merges and pushes the fix back. | Nothing beyond the universal baseline, plus the project's own quality-gate command to prove a resolution. Phase 6 reads it from the same place `/vcs-check` does. |
| `pr-patrol` | A loop that never ends. Each pass finds every open PR with red CI or a merge conflict. It works each one to green in parallel, one background worker per PR, then starts the next pass. When a pass finds nothing, it sleeps about an hour. Run it as `/loop /pr-patrol`. | Everything `resolve-pr-conflicts` needs. Also `babysit-ci`, which it calls for red CI. A Forgejo repo uses the Forgejo scripts of `tools/forgejo/`. A repo whose `origin` is `github.com` uses `gh`. |
| `feedback-fetcher` | The third buddy of `pr-patrol`, which runs it each pass. Finds new comments, reviews, and requests for changes on open PRs, on Forgejo and on GitHub. Tells the session that owns each PR, and prepares a fix for the obvious ones. It pushes and replies only after the user agrees. | `bin/vcs-feedback.sh`. A live session list to find the owner. |
| `dev-session` | Turns the session into a **clearinghouse** for a project's room. It reads `.claude/dev-session.yaml` and starts each subsession: a lead, services, spikes, a merge queue, a patrol. It then watches CI for every PR, triages each red check, and keeps every session busy. Juniors and merging need a grant in the user's own words. See [Dev-Session.md](docs/Topics/Dev-Session.md). | A copy of `templates/dev-session.yaml`, filled in. `bin/check-dev-session.py` checks it. `skills/dev-session/heavy-job.sh` queues heavy jobs on one lock, for a small machine. A project's own rules go in the room file, never in the skill. Needs `pr-patrol`, `triage-loop` and `all-good` for the patrol and the nudge. |
| `dev-session-stop` | Ends the room in order. Winds down every session, settles every PR, files the leftover work as issues, archives the sessions, stops the tick, and reports what only the user can do. | A room that `dev-session` started. |
| `status-of-the-room` | Reports the state of the room in one pass: load, `main` CI, every open PR with its live status and owner, every linked session. It also prints a features table. Then nudges each idle session once. The tick of `dev-session` calls it. | `dev-session`. Also works alone. |
| `dev-task` | Routes one freetext task. Finds a linked session that can take it, or starts one the way `dev-session` does. Finds the matching issue, or files one with the method of `file-an-issue`. Links the issue to the owner with an `Owner:` line, and reports who owns it. Never merges. Run it as `/dev-task <task>`. | `dev-session` and its room file. `file-an-issue` for the issue method. |
| `dev-land-it` | Draws a roadmap from the topics of a thread to landed. It reads the live state of each PR and issue first. Gold marks a step with nothing in its way. Orange marks a step that waits on a running check. Gray marks a step that waits on an earlier step. Teal marks a finished step. | The Forgejo scripts and the visual tool. |
| `dev-with-me` | Starts a coworking session on one topic. It brings up a light environment for the worktree, opens it in the browser pane, and changes it in small steps while the user watches. A test chaser session runs the test suites, so the coworking session never waits on them. It holds every commit until the user ends the work, then splits the work into commits and PRs. In a `dev-session` room, the clearinghouse starts the coworking in a subsession. Run it as `/dev-with-me <topic>`. | The `preview_start` browser pane. A topic file in the project that names its server, watchers, database, and sign-in. |
| `dev-merger` | The skill of the `merge-queue` role. It evaluates each open PR of the room in number order and lands the ready ones, one at a time. Each PR passes seven gates: candidate, `main`, green on the live head, reviewed diff, order, merge, and `main` again. A red workflow on `main` stops all merging. | A room that `dev-session` started, with `grants.merge_queue`. Also works alone. |
| `questions-keeper` | Keeps one private page per project where the user answers open decisions and asks their own questions. It passes each answer to the session that owns it. It also presents a set of working swatch pages with `tools/swatch/`. `build.py` makes the page from `template.html`, with a background pastel from the project name. | The artifact tools of the client, with `db`, `comments` and `assets`. |
| `dev-metatron` | The skill of the `metatron` role. It asks the user each question that an unattended session recorded in a shared, uncommitted queue, and sends the answer back. It also searches for decisions that nobody recorded. Test: `bin/metatron.test.sh`. | A room that `dev-session` started. Also works alone. Needs `jq`. |
| `dev-janitor` | The skill of the `janitor` role. On a timer, it reviews each open session. It unblocks a stopped one, saves uncommitted and unpushed work, and archives finished work, and work that it proves redundant. It files a step that waits for the user as an issue, then clears the session. It asks only through the metatron. It never deletes. | A room that `dev-session` started. It only reports without `grants.sweep`. Needs `all-good`. |
| `workteam` | Run from a **meta session that has no repo**. It runs one effort across many repos. It admits issues by a table. It starts one worker per task inside the target repo and relays results. It merges only verified green PRs, under a user grant. It pins the shared build host and reports each tick. Run it as `/loop 5m /workteam`. See [Meta-Project-Workteam.md](docs/Topics/Meta-Project-Workteam.md). | `pr-patrol` for sick PRs, `start_session`, and a user merge grant. A project supplies its own `cc-pin` helper if it has a build host that suspends. |
| `tell-me-about-it` | Answers a list of topics with one table: topic, status (`ready`, `merged`, `busy`, or `not started`), and a short description. Each status has a check. It reads the live head CI of each PR, the environment status, the linked sessions, and the tracker. It adds the threads that the user did not list, and ends with the decisions only the user can make. Read-only. Run it as `/tell-me-about-it [topics]`. | The Forgejo scripts. The project's `CLAUDE.md` names its tracker command and status addresses. Works alone, and `status-of-the-room` covers a whole room. |
| `whats-next` | Answers "what is next?" It reads the TODO files, the memory, the tracker, and the session transcripts. It collates the open work. That covers a red PR and a merge conflict. It keeps a git-excluded report in `.whats-next/` to compare on the next run. It asks short blocker questions for each task. It then offers tasks to start in parallel, with a session count sized to the free CPU, memory, and disk. Run it as `/whats-next`. | The universal baseline. It skips any source the project lacks and says so in the report. `ask-me-questions` writes any answer back to the tracker. |
| `pr-backlog` | Reviews the open PRs with the user. Builds owner-labelled tables, lists the PRs that await review apart from the work to do, and flags a redundant or stale PR. It then asks which of the user's own PRs to work. It changes nothing. Run it as `/pr-backlog`, or before a `dev-session` lead. Ported from sw-agents. | `vcs pr list` and `vcs pr status`. |
| `ask-me-questions` | Harvests open decisions from the tracker and code. Puts them to the user as `AskUserQuestion` popups. Writes the answers back. | Nothing beyond the universal baseline. |
| `unblock` | Finds each blocker that waits on the user. Shows the context and each picture before it asks. Sorts each item into feedback (a decision or an approval) or remote hands. Remote hands are steps only the user can do, such as a browser-only action, an admin setting, or a secret. Prints one table, asks the feedback as popups, gives each hands item as exact steps with a check, and writes the result back. Run it as `/unblock [scope]`. | The Forgejo scripts. Works alone or in a `dev-session` room. `ask-me-questions` covers tracker scoping. |
| `issue-triage` | Checks the whole tracker matches the code. Orders it into waves. Groups related issues. Unsticks conflicted PRs. Starts the top group as a PR. | An actively used Forgejo tracker (milestones, labels) worth checking. A project with a handful of untriaged issues gets less out of this than one running a real backlog. It runs `resolve-pr-conflicts` internally, so it needs the same quality-gate hookup. |
| `triage-loop` | Runs `issue-triage`'s read, verify, order, and group steps. Then it works the backlog as a **ward**. It counts the beds (worktree stacks) the machine can hold open, and admits that many *isolated* patients (issue groups that touch no common file). It runs auto by default: it admits to background workers that heartbeat a five-word status onto the task list. `interactive` instead admits one work chip per patient, and each session hands back when it finishes. On each round with blocking questions, it offers one **consult** chip. When the user selects it, the consult runs `ask-me-questions`, updates the issues, and tells the triage loop which issues changed. | Everything `issue-triage` needs, plus a workflow that can run several worktrees in parallel (a stack-per-worktree setup, or equivalent). On a machine with one bed, this collapses to `issue-triage` with extra measurement overhead. The default also means nobody approves the commits each worker makes, so a project that wants a human gate runs `/triage-loop interactive`. |
| `file-an-issue` | Takes a freetext issue report. Adds the context of the tracker, the code, and the session. Asks only what stays undefined. Lints every string it will persist. Files it in Forgejo without a go-ahead, and shows the filed title and body. Then wakes this project's running `triage-loop` worker, or starts one in a fresh work chip. | Nothing beyond the universal baseline for filing itself. Phase 4's lint needs `bin/lint-prose.sh`, the symlink to this repo's canonical `tools/vale/lint-prose.sh`. Without that symlink, Phase 4 is a no-op. Phase 6 is a no-op on a project that has not adopted `triage-loop`. |
| `all-good` | Checks the *current* checkout for anything uncommitted: edits, untracked files, gitignored-but-present secrets, stray stashes. Reports each as salvage-into-a-PR, safe-to-discard, or back-this-up-before-it is-lost. Exits with a plain "All good" or a short table. Read-only, with no side effects. | Nothing beyond the universal baseline. |
| `self-check` | Checks that a consuming project's own wiring works: the submodule, every symlink, the `CLAUDE.md` imports and quality-gate table, and the Vale-based lint if adopted. It complements `hooks/check-wiring.sh`'s automatic per-session check with the parts that need judgment. | Nothing beyond the universal baseline. |
| `latest-latest` | The other half of `self-check`. `self-check` reads the wiring and judges it. This skill makes it whole. It fast-forwards `main`. It proves the submodule pin moves forward, then moves it. It copies each missing tool pin into the project's `mise.toml`. It runs `bin/install.sh`. It proves the result with `check-wiring.sh --ci`. Then it commits the bump on a branch and opens the pull request. `check` only reads. The skill also records each fault of a bump, such as the `vcs` binary that each write script needs. | The universal baseline, plus `mise` for the tool pins. Permission for the commit and the push follows the project's [working agreement mode](docs/Topics/VCS.md#working-agreement-mode). |
| `ci-pipeline-docs` | Writes or updates the doc and the Mermaid diagrams for each CI workflow, from the workflow files and `templates/ci-pipeline-doc.md`. It follows [CI-Pipelines.md](docs/Topics/CI-Pipelines.md). `self-check` and the weekly pass name the workflows that need it. | The `bin/check-pipeline-docs.sh` link, which the installer makes. |
| `weekly-qc` | Runs a quality-control (QC) pass on a fixed schedule that a per-push check misses. It checks the full suite on `main`, `/audit-docs`, a live build, dependencies, flaky tests, and `/dead-code report`. It compares each CI pipeline doc with its workflow. It also runs a security and health review from a checklist. It then runs the project's own tasks from `docs/weekly-qc.md`. It files each regression as a new Forgejo issue. Fixes nothing itself. | A schedule (a Forgejo Actions cron trigger, or equivalent), plus the project's own quality-gate command. |
| `hourly-qc`, `daily-qc`, `monthly-qc` | The other three cadences beside `weekly-qc`. Hourly reads state only. Daily adds a stalled-PR check, a state file check, and an install check. Monthly audits drift: the pin, tool versions, labels, and README tables. Each runs the project's own tasks from `docs/<cadence>-qc.md`, files each regression, and records its result in the state file. The `run-late-checklists.sh` hook starts an overdue one by itself. See [Checklists.md](docs/Topics/Checklists.md). | The state file helper, which the installer links. The hourly cadence also takes a cron trigger for a quiet repo. |
| `dead-code` | Finds the dead code in a PHP or Go project, with the dead code that a baseline hides. Sorts each finding into delete, keep with a reason, or false positive. `report` mode only reads. `fix` mode deletes the confirmed dead code on a branch, and makes the baseline smaller. | The dead-code gate from `languages/php/` or `languages/go/`, plus the project's own quality-gate command for `fix` mode. |

Each skill states its own project-specific seams inline. This includes frontmatter
`allowed-tools` that need extending with the project's build and test commands, and illustrative
script and Makefile-target names to swap for whatever the project actually ships. No skill
assumes a stack. Read the skill before symlinking it, not just this table.

Three more skills exist purely as **internal helpers**, called by the skills listed earlier.
`babysit-ci` watches one PR to green-and-mergeable. `ward-cleanup` reaps stale
`.claude/worktrees` checkouts before `triage-loop` counts beds. `ward-status` prints
`triage-loop`'s own board, read-only. Each also works fine invoked standalone. A project
does not adopt them on their own, the way it adopts the skills in the earlier table.

#### How the skills call each other

```mermaid
flowchart LR
    Loop["/loop 6h\n(generic scheduler skill)"] -.->|reruns on a timer| TL

    TL["triage-loop"] -->|"Phases 1–5, unchanged"| IT["issue-triage"]
    TL -->|"before every bed count"| WC[["ward-cleanup"]]
    TL -->|"prints the ward board"| WS[["ward-status"]]
    TL -->|"watch an admitted bed\nto green-and-mergeable"| BC[["babysit-ci"]]
    TL -->|"unstick a patient's\nconflicted PR"| RP["resolve-pr-conflicts"]
    TL -->|"consult chip: blocking\nquestions, reports back"| AQ["ask-me-questions"]
    TL -->|"a worker's ready-to-archive check"| AG["all-good"]

    IT -->|"Phase 6: unstick every\nconflicted PR, worst-first"| RP
    BC -->|"a fresh conflict appears\nwhile watching"| RP
    IT -->|"Phase 6: before staging,\nin the worktree it lands a group in"| AG
    RP -->|"Phase 8: before removing\nthe scratch worktree"| AG
    WC -->|"on a flagged (dirty) worktree,\nthe salvage/discard call"| AG

    IT -.->|"writes '## What is\n*not* established'"| AQ
```

Solid arrows are an actual invocation: one skill's own steps say "run `/other-skill`." Dashed
arrows show a weaker relationship, not a call. `/loop` re-fires `triage-loop` on a timer.
`issue-triage` leaves open questions in an issue body that `ask-me-questions` later picks up.
Double-bordered boxes are the three internal helpers listed earlier. The rest are the five in
the table.
`ask-me-questions` and `all-good` are always leaves. Nothing they do invokes another skill in
this set.

### Maintaining this repo

`skills/port-to-sw-agents` is not for a consuming project. It does not symlink out. It is this
repo's own tool for keeping [sw-agents](https://github.com/manuevo-tech/sw-agents), the
Shapeways sibling of this repo, in sync. It diffs both repos, ports what is missing on each side
into the other's own tooling and voice, and opens a PR. Run it here, not from a consuming
project. The symlink `.claude/skills/port-to-sw-agents` makes Claude Code load it in this
repo's own sessions as `/port-to-sw-agents`.

### This repo's own build checks (dogfooding)

`.github/workflows/ci.yml` checks this repo by the same standards it asks consuming
projects to adopt. It has no app code to test, so every job checks docs, skills, hooks, and
the pipeline itself:

| Job | Checks | Backing script/tool |
|---|---|---|
| ASD-STE100 (Vale) | Every in-scope doc, plus every source-code comment `.vale.ini` covers, on every PR and every push to `main`. No backlog exception | `.github/workflows/ci.yml` calls `lint-prose.yml` (`mode: full`) → `bin/lint-prose-quality.php --all --code` |
| Markdown structure | Broken tables, missing fenced-code languages, bad link fragments | `markdownlint-cli2` (config: `.markdownlint-cli2.jsonc`) |
| ShellCheck | `bin/*.sh`, `hooks/*.sh`, `scripts/*.sh`, `tools/**/*.sh` and `languages/**/*.sh` are clean shell | `ludeeus/action-shellcheck` |
| VCS guard test table | Each row of `hooks/vcs-guard.test.sh` gets the verdict it expects | `hooks/vcs-guard.test.sh`, with Vale installed |
| Installer | `bin/install.sh` installs, repeats without change, keeps the settings the project owns, and reports a stale copy and a moved pin | `bin/install.test.sh` |
| Own install | This repo passes its own install check, so the committed `.claude/` matches the installer | `bin/install.sh --check` |
| actionlint | The workflow file itself parses, per VCS.md's "lint the workflows" rule | `actionlint` (suppressions, if any: `.github/actionlint.yaml`) |
| Skill/command frontmatter | Every `SKILL.md`/`commands/*.md` frontmatter block that exists is well-formed | `scripts/check-frontmatter.sh` |
| SVG files are valid images | Each tracked SVG file is well-formed XML, with an `<svg>` root in the SVG namespace and a `viewBox`. The job runs the test table first | `bin/lint-svg.sh`, tested by `tools/svg/lint-svg.test.sh` |
| Failure issue reporter | `notify-on-failure.sh` opens, updates, and closes the right issue for each result. It sends the token only in a header. The test uses a stub `curl` | `tools/forgejo/notify-on-failure.test.sh` |
| Doc link targets resolve | Relative links in every Markdown file point at real files. Links in code and `…` placeholders do not count | `scripts/check-doc-paths.sh` |
| Pipeline docs match workflows | A pull request that changes a workflow also changes its doc. The job tests the check first | `scripts/check-pipeline-docs.sh diff origin/main HEAD`, tested by `scripts/check-pipeline-docs.test.sh` |
| Changelog and feature list | A consumer-facing change adds a file under `.changelog/`. Each file keeps its shape. `CHANGELOG.md` takes no new entry. A new skill has a row in the skills table. The label `no-changelog` skips the entry rule | `scripts/check-changelog.sh`. Test: `scripts/check-changelog.test.sh` |
| No AI-attribution trailers | No commit in the range carries `Co-Authored-By: Claude` or similar | `scripts/check-commit-attribution.sh` |
| Submodule pins move forward | Any touched gitlink is a descendant of its old commit | `scripts/check-submodule-pin-direction.sh`. This is a no-op here, since agent-standards has no submodules, kept as the reference implementation. |
| Secret scan | No credential-shaped string in the scanned history | `gitleaks` |
| Tree in sync | Every tracked symlink resolves. This repo has no submodules, so only the symlink check does anything here | `tools/git/lint-tree-sync.sh` |

**`tools/vale/lint-prose.sh` has two ways in, not one.** A person or a skill runs it by hand
before posting a PR or issue body or a comment, the same as always.
`.github/workflows/lint-tracker-prose.yml` runs it a second time, after the fact, on the PR or
comment Forgejo already has. This is the net for text that skipped the by-hand check. It also
runs `scripts/check-text-attribution.sh` on the same text. That script is the PR-body/comment
counterpart to `scripts/check-commit-attribution.sh`'s commit-message check. ShellCheck covers
the script files themselves. The earlier ASD-STE100 job covers the rules both prose callers
apply.

`scripts/docs-only-change.sh` classifies a diff as docs-only or not, per VCS.md's own rule. This
repo's CI does not gate on it today, since none of the earlier jobs are expensive enough to need
skipping. A consuming project with a real build and test suite wires its own expensive jobs
behind this classifier's output, the way `ci.yml`'s own `changes` job pattern
[VCS.md](docs/Topics/VCS.md#skipping-automated-checks-on-docs-only-changes) describes.

Treat this pipeline as the reference implementation, not an import. A consuming project
copies the jobs that fit its stack and drops the rest. `vale-ste100` and `actionlint` apply
to any project that adopted those pieces. `markdownlint`, the frontmatter check, and the
doc-paths check apply to any project with `skills/`, `commands/`, or `docs/Topics/`. The `svg`
job applies to any project that tracks an SVG file.
`submodule-pin-direction` only earns its keep once a project actually consumes
`agent-standards` (or any other submodule) and can go backwards.

### Requirements on the consuming project

`vcs-check` and `ci-local` do not hardcode tool invocations. Projects differ: host `composer`
versus `docker compose exec <service> ...`, PHPUnit-only versus PHPUnit, PHPStan, and
php-cs-fixer together. Instead, they read the consuming project's own root `CLAUDE.md` for a
"Quality gate" table, or an equivalent link to `docs/Topics/Testing.md` or `CI.md`, that names
the concrete checks and how to run them. Keep that table accurate locally. These commands are
only as good as it is. `resolve-pr-conflicts` and `issue-triage` read the same table to prove a
merge or a started group. One table serves several consumers.

A project on a Forgejo host also keeps `docs/story-boards.md`. It holds the story table (each
project board's id, story, mode, scope, and link) and the exempt list. `issue-triage`,
`triage-loop`, `file-an-issue`, and `story-board-check.js` all read it. See
[Story-Boards.md](docs/Topics/Story-Boards.md) for its shape. A project that lives only on
GitHub needs no such file.

## Consuming this in a project

Add as a submodule, conventionally at `.claude/agent-standards`:

```bash
git submodule add https://git.grey.ooo/Grey.ooo/agent-standards.git .claude/agent-standards
```

Use the SSH address when `ssh -T git@git.grey.ooo` works. The HTTPS address can ask for a
password. Run `tools/clone-address.sh git.grey.ooo Grey.ooo/agent-standards` to get the right
address. It prints the SSH address when SSH works, and the HTTPS address when it does not.

Then run the installer. It does the baseline in one step and records what it matched. See
[Install and update](#install-and-update):

```bash
.claude/agent-standards/bin/install.sh
```

The sections below explain each piece, and cover the optional ones the installer leaves out.

> **Every clone and every worktree must initialise the submodule.** Run
> `git submodule update --init --recursive`. If you do not, `.claude/agent-standards/` stays
> empty. The `@` imports then resolve to nothing, and each symlink in the sections below
> dangles. Claude Code shows no error for this. The session runs without the working
> agreement, and nobody sees why.
>
> Submodules are per-worktree. An `--init` in the main checkout does not populate a worktree
> that you make later with `git worktree add`. The opposite is also true. Add the
> [session-start wiring check](#session-start-wiring-check-recommended) to catch it.

**Root `CLAUDE.md`:** replace the project's own "Answering style" / "Documentation style"
prose with an import line, and keep project-specific tables (stack, paths, quality-gate
commands) local:

```markdown
@.claude/agent-standards/CLAUDE.md
```

**VCS doc:** do not `@`-import `VCS.md`. It is 111 KB, about 28,000 tokens, and an import loads
on every turn of every session. Import the digest instead (about 6 KB), and read the full
section of `VCS.md` at the point of action. See `docs/Topics/Token-Savings.md`:

```markdown
@.claude/agent-standards/docs/Topics/VCS-Digest.md
```

**Tooling doc:** do not import it either. `CLAUDE.md`'s tooling callout links to
`docs/Topics/Tooling.md` by relative path, so a consuming project needs that path to resolve.
Read it when you need a one-off tool:

```markdown
@.claude/agent-standards/docs/Topics/Tooling.md
```

**Language/framework layers (optional):** import only the ones that apply, alongside the
universal `CLAUDE.md` import:

```markdown
@.claude/agent-standards/languages/php/CLAUDE.md
@.claude/agent-standards/frameworks/symfony/CLAUDE.md
```

**PHP coverage gate (optional):** if the project adopts the ParaTest/100%-coverage convention,
symlink the vendored gate script instead of copying it:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/languages/php/bin/coverage-gate.php bin/coverage-gate.php
```

**Slash commands:** symlink each one into `.claude/commands/` so Claude Code picks it up:

```bash
cd .claude/commands
ln -s ../agent-standards/commands/audit-docs.md audit-docs.md
ln -s ../agent-standards/commands/vcs-check.md vcs-check.md
ln -s ../agent-standards/commands/ci-local.md ci-local.md
```

**Stop hook (optional):** symlink the script into `.claude/hooks/`, then wire it up in
`.claude/settings.json` (there is no autodiscovery for hooks the way there is for commands and
skills):

```bash
mkdir -p .claude/hooks
cd .claude/hooks
ln -s ../agent-standards/hooks/stop-recap.sh stop-recap.sh
```

```jsonc
// .claude/settings.json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/stop-recap.sh" }] }
    ]
  }
}
```

### Task-list convention (optional)

Symlink the hook script, the same pattern as `hooks/stop-recap.sh`:

```bash
mkdir -p .claude/hooks
cd .claude/hooks
ln -s ../agent-standards/hooks/validate-tasklist.sh validate-tasklist.sh
```

`env` and `hooks` cannot come in through an `@` import the way a doc can. Run the install
script instead. It creates the symlink, when it is missing, and merges the canonical `env` and
`hooks` fragment into the project's own `.claude/settings.json`. It does not touch a key it
does not own:

```bash
.claude/agent-standards/bin/install-tasklist-hook.sh
```

Safe to run again. Run it once more after a submodule bump that changes
`hooks/tasklist-hooks.settings.json`. See [TaskList.md](docs/Topics/TaskList.md) for what the
fragment sets, and why.

### Prose-style linting with Vale (optional)

[Prose-Primer.md](docs/Topics/Prose-Primer.md) is what a session reads before it writes. It
turns the rules these scripts check into habits, so a draft passes on the first run.

Symlink both wrapper scripts and the config. The actual rules never need copying, since
the shared `vale.ini` points `StylesPath` straight into this submodule:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/tools/vale/lint-prose-quality.php bin/lint-prose-quality.php
ln -s ../.claude/agent-standards/tools/vale/lint-prose.sh bin/lint-prose.sh
ln -s .claude/agent-standards/tools/vale/vale.ini .vale.ini
```

**Symlink all three. Do not copy any of them.** The rules and the scripts that apply them are
the same in every project, by design. A copied script drifts, and then two projects report
different results on the same text.

Needs [Vale](https://vale.sh) on `PATH` (a single static binary, pinned the same way the
project already pins any other one, for example through `mise`), PHP, and `jq`. Pin the
latest Vale release. [Tooling.md](docs/Topics/Tooling.md#vale-follow-the-latest-release) lists
every pin.

**Use the reusable workflow for CI instead of hand-copying steps.**
`.github/workflows/lint-prose.yml` wraps `php bin/lint-prose-quality.php`. It installs Vale,
PHP, and Node (for alex) itself. It has two modes: `diff` (PR-scoped, the default, a cheaper
check) and `full` (whole tree, `--all --code`, what this repo's own `ci.yml` runs on every PR
and push, no backlog exception). Call it instead of reproducing its steps. Pin to a commit hash
on this repo's `main`, not the branch name. Forgejo Actions resolves a cross-repo `uses:` by
full address, not by GitHub's `owner/repo/path@ref` shorthand:

```yaml
jobs:
  lint-prose:
    uses: https://git.grey.ooo/Grey.ooo/agent-standards/.github/workflows/lint-prose.yml@<sha>
    with:
      mode: full
      # This repo's own `bin/lint-prose-quality.php` and `.vale.ini` are the real files, checked
      # out at repo root — its own callers in this file's `ci.yml` never set this. A consuming
      # project's copies are the symlinks made above, into wherever the submodule sits, so it
      # names that path here. `actions/checkout` does not initialize submodules on its own —
      # omit this and both symlinks dangle, and every step fails with "Could not open input
      # file".
      submodule-path: .claude/agent-standards
```

Run diff-mode on every PR, the same as the local pre-push hook. Run full-mode on push to `main`.
Use a `workflow_dispatch` trigger, or a scheduled run, if the tree carries a prose backlog when
this is first adopted. `lint-prose.yml`'s own `full`-mode comment explains why.

Read `lint-prose-quality.php`'s own docblock before relying on it. It explains the diff-scoping
and the `--code` opt-in for source-code comments. It also explains the zero-tolerance policy:
every finding from the project's own style and the two vendored ones blocks. Finally, it explains
why two entries from the standard's own word table are not checked.

`bin/lint-prose.sh` covers the other half: text that no file holds yet. It takes stdin, a file
path, or an inline string, and it applies the same rules with the same zero-tolerance policy. A
person or a skill calls it by hand before posting a draft issue body, a PR body, or a comment.
The `file-an-issue` skill's Phase 4 is the worked example.
`.github/workflows/lint-tracker-prose.yml` is the second, after-the-fact check. It re-runs the
same script, plus `scripts/check-text-attribution.sh`, on a PR body or comment Forgejo already
has, on `pull_request_target` and `issue_comment`, and flags a blocking result with a reply
comment. Each text gets one flag, which later runs edit or delete. Copy that workflow and
`scripts/tracker-prose-flag.sh`. It is not a `workflow_call`, so a webhook-triggered workflow needs
its own `on:` block per repo. Then point it at a token secret with comment permission. This
repo already has one at the org level
(`GREYOOO_WRITE_PAT`). A project without an equivalent needs its own repo-level secret instead.
Without a working token it still lints in its own job log. It just cannot post the flag comment.
See that file's own comment for where to create one.

| Job | Script | Input |
|---|---|---|
| Tracked prose, diff-scoped or whole-tree | `bin/lint-prose-quality.php` | Every Markdown file, `**/*.md` |
| One scratch file a skill just wrote | `bin/lint-prose-quality.php --file <path>` | A path on disk |
| Text with no file at all | `bin/lint-prose.sh` | stdin, a path, or an inline string |

#### Which comments the tracker check skips, and which flags it clears

| Case | What happens |
|---|---|
| A flag comment. It holds the `<!-- lint-tracker-prose:` marker | Skipped. A flag must never lint itself |
| A claim line. Its first line starts with `⏳ claim` and one space, the prefix from [VCS.md](docs/Topics/VCS.md#the-claim-line) | Skipped. An edit to it clears any flag it drew before this skip existed |
| A comment someone deleted | Forgejo sends no event for a deletion. The next run on the same issue deletes the flag (`scripts/tracker-prose-flag.sh prune`) |
| A flag from before the marker line (PR #136) | No run can find it. Delete it by hand, as the next steps say |

`scripts/tracker-prose-skip.sh` makes the skip decision. `scripts/tracker-prose.test.sh` is its
test table, and the table for `prune` and `clear`. CI runs it.

To clear a flag from before the marker line, list the comments on the index. An old flag
starts with the flag text and has no marker:

```bash
vcs comment list <idx> \
  | awk -F'\t' '$4 ~ /^This text (doesn|has an AI-attribution)/ && index($4, "<!-- lint-tracker-prose:") == 0 { print $1 }'
vcs comment delete <id>
```

Anyone with write access to the repo can delete it. The session that sees it deletes it.

### Git hooks with hk and mise (recommended)

hk runs a lint on each commit and the unit tests that cover the changed files on each push.
mise installs hk and the tools it calls. Copy `templates/hk.pkl` to the project root, merge
`templates/mise.toml` into the project's `mise.toml`, and write the pre-push test command. The
user installs the hooks once, with `mise run hooks`. A session never installs them. See
[Git-Hooks-hk.md](docs/Topics/Git-Hooks-hk.md) for the steps. [CHANGELOG.md](CHANGELOG.md)
holds the entry for that change. A project with no `hk.pkl` gets a note at session start.

### Vector image lint (recommended)

A broken SVG file shows as a broken image in a browser and on the forge. No other check finds
it. Symlink the lint into the project's `bin/`:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/tools/svg/lint-svg.sh bin/lint-svg.sh
```

Needs `python3` and `git` on `PATH`. Nothing else. The parser is Python's standard
`xml.parsers.expat`. `xmllint` needs an extra package on a Debian-based runner.

| Check | Result |
|---|---|
| The file is well-formed XML | Blocks |
| The root element is `<svg>` in `http://www.w3.org/2000/svg` | Blocks |
| The root `<svg>` has a `viewBox`. Without it, the image does not scale in Markdown | Blocks |
| A `<style>` block has `prefers-color-scheme`, but an element sets a fixed `fill` or `stroke` colour | Advisory. A CSS rule can override the colour, so a person must look |

With no arguments, the script checks every `*.svg` file in `git ls-files`. It skips symlinks,
submodules, and any path under `vendor/` or `node_modules/`. With arguments, it checks only
those files. Each fault prints as `file:line:column: error: message`. The exit is 1 on any
blocking fault.

Add it as a CI step:

```yaml
      - name: Lint the tracked SVG files
        run: ./bin/lint-svg.sh
```

A real fault shows why this check exists. A render script ran Graphviz, then used `awk` to put
a `<style>` block after the first line that holds `<svg`. Graphviz 16.1 writes the open tag
over two lines. The `<style>` block went inside the tag, and it broke all 8 diagrams in that
repo. A script that edits generated SVG must parse it as XML, not match lines. Run this lint
after every render.

### Session-start wiring check (recommended)

`hooks/check-wiring.sh` tests two things: the submodule has content, and every symlink in
`.claude/commands`, `.claude/hooks` and `.claude/skills` resolves. It prints nothing when the
wiring is good. It prints a warning and the fix when the wiring fails. It always exits 0.

**Copy this one. Do not symlink it.** Every other file here uses a symlink, but this script
reports on the submodule being absent. A script inside the submodule does not exist in that
state, so it can never run. Each project keeps its own copy. `bin/install.sh` makes the copy,
registers the hook, and copies the file again when the canonical one changes:

```bash
.claude/agent-standards/bin/install.sh
```

A `SessionStart` hook writes its stdout into the session as context, so the warning reaches
Claude at the point it matters. The installer registers this entry in `.claude/settings.json`:

```jsonc
// .claude/settings.json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command",
        "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/check-wiring.sh", "timeout": 15 }] }
    ]
  }
}
```

Also tell the project's own root `CLAUDE.md` to run it. The hook needs
`.claude/settings.json`, and that file is easy to forget or to block. `CLAUDE.md` always
loads, so a line there is the backstop:

> **First action in any session: run `.claude/check-wiring.sh`.** Silence means the wiring is
> good. Output means the shared working agreement is not loaded. Fix it before you start work.

The script also runs `bin/install.sh --check`. That finds a stale copy of itself, a missing
symlink or settings entry, and a submodule bump with no install run since. See [Install and
update](#install-and-update).

**A project can own a copy.** The wiring check fails on a real file where a symlink into
`.claude/agent-standards` belongs. A project that must change one shared skill, command, hook,
or bin script lists that path in `.claude/own-copies`. One entry on each line: the path from the
project root, then a reason. The check skips a line that starts with `#`, and it skips a blank line.

```text
# Copies this project owns.
.claude/skills/dev-session          The room needs a custom role
.claude/commands/dev-session.md     The command names that role
```

`bin/install.sh` reads the list. It never links and never overwrites a listed path. The check
still fails in these cases:

- a real file or directory that the list does not name
- a listed symlink, or a listed path with no file behind it
- a listed entry with no reason
- a listed path that the installer does not link (a typo)

The list covers `.claude/skills/<name>`, `.claude/commands/<name>.md`, `.claude/hooks/<name>`,
and `bin/<name>`. A copy gets no updates from the submodule. The project keeps it current by hand.

**A fault blocks the commit.** `hooks/vcs-guard.sh` runs `check-wiring.sh --ci` before each
`git commit` and `git push`. It refuses the command and prints the fault when that check fails.
A warning at session start is easy to read past. A refusal is not. The guard checks the tree
that the command commits in, because CI checks that tree. It falls back to `CLAUDE_PROJECT_DIR`
when that tree has no `check-wiring.sh`. The refusal names the directory it checked. A
background worker in an isolated worktree can have a `CLAUDE_PROJECT_DIR` that names another
checkout, so an install run in the wrong tree fixes nothing. See
[Triage-Loop-Stalls.md](docs/Topics/Triage-Loop-Stalls.md#the-guard-checks-the-wrong-tree). Set
`AGENT_STANDARDS_WIRING_GUARD` to `off` in the `env` block of `.claude/settings.json` to turn
this off on purpose.

**CI mode (recommended):** the `SessionStart` hook only runs when someone starts a Claude
Code session. Wiring drift between sessions (an import line removed, the quality-gate table
deleted) goes uncaught until the next one starts. `--ci` closes that gap: the same checks,
plus the two facts `skills/self-check` otherwise verifies by hand (the `CLAUDE.md` import, a
documented quality gate). It prints to stderr and exits non-zero instead of a silent `0`. Call
the canonical copy directly. CI's own checkout step already fails the job if the submodule
does not come down, so there is no bootstrapping problem to work around here:

```yaml
jobs:
  agent-standards-wiring:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          submodules: true
      - run: .claude/agent-standards/hooks/check-wiring.sh --ci
```

### Session-start workroot-branch check (recommended)

`hooks/check-workroot-branch.sh` warns when the main checkout sits on something other than its
default branch. This is the checkout every `git worktree add` in the project branches off of. It
only fires once the project actually has a linked worktree open. A lone checkout mid-feature-work
on its own branch is not the "workroot" role this guards. It only *warns*: it never switches
branches for you, since there may be a reason someone parked it there.

Unlike `check-wiring.sh`, this one has no bootstrapping problem, so symlink it like any other
hook:

```bash
mkdir -p .claude/hooks
cd .claude/hooks
ln -s ../agent-standards/hooks/check-workroot-branch.sh check-workroot-branch.sh
```

```jsonc
// .claude/settings.json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command",
        "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/check-workroot-branch.sh", "timeout": 10 }] }
    ]
  }
}
```

### Version control guard hook (recommended)

`hooks/vcs-guard.sh` reads each `Bash` command before it runs, in every permission mode. It
refuses the commands that break [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints):

- Any `gh` call, also inside a chain such as `cd x && gh pr view`.
- A force-push: `--force`, `-f`, `--force-with-lease`, or a `+refspec`.
- `--no-verify`, or `git commit -n`.
- A commit on `main` or `master`, also through `git -C <dir>`.
- A commit on a branch that fails the project's `scripts/lint-branch-name.sh`.
- An AI-attribution line in a commit message or in `tea` or `fj` text.
- ASD-STE100 words, semicolons, and dashes in a commit message or in `tea` or `fj` text.
- A direct `tea` or `fj` command that writes to an issue or a pull request. Each refusal names
  the command to use, for example `vcs pr merge` for `tea pulls merge`. The full list of
  refused commands is in
  [VCS.md](docs/Topics/VCS.md#direct-tea-and-fj-writes-the-guard-refuses-them).
- A call to `vcs issue`, `vcs pr`, `vcs comment`, `vcs label`, or `vcs milestone` whose text
  fails the prose lint. This is the command lint. The refusal prints the findings. A call to an
  old `forgejo-*.sh` or `vcs-*.sh` wrapper name gets the same lint.
- A Bash command that holds `git commit` (or `vcs git commit`) together with another step. Run the
  commit as its own call, and read its whole result. See
  [VCS.md](docs/Topics/VCS.md#run-the-commit-alone-read-its-whole-result-first).
- A bare `git commit`, `git push`, `git merge`, `git rebase`, a `git branch` that writes,
  `git switch -c`, or `git checkout -b`. The refusal names the `vcs git` command to use. The
  read-only commands stay open. Set `AGENT_STANDARDS_BARE_GIT=allow` in the settings `env` block to
  turn this refusal off. See [Controlled-Scripts.md](docs/Topics/Controlled-Scripts.md).

The script lint skips one text: a `--body-file` of a comment verb that holds one exact claim
line, in the form `⏳ claim host=<h> session=<s> pid=<p> since=<t>`. A title and a body never
skip. See [The claim line](docs/Topics/VCS.md#the-claim-line).

A `permissions.deny` pattern matches only the start of a command. The hook reads the full text,
so `git -C x push --force` cannot get past it.

The hook reads two files from the project. When a file is absent, the hook skips that one check
and lets the command run:

| File | Check |
|---|---|
| `scripts/lint-branch-name.sh` | The branch name. A commit on `main` still gets a refusal without it |
| `.vale.ini` | The ASD-STE100 prose check. It runs only the `ASD-STE100` style and `Microsoft.Dashes` |

The prose check leaves out the other Microsoft and Readability rules. A grade score means
nothing on a one-line subject. With every rule on, the hook refused 11 of 12 recent commit
messages in one repo. The docs lint in CI still runs every rule.

The hook needs `jq` and `perl`. It fails open when `jq` or `vale` is absent. Run its test table
with `hooks/vcs-guard.test.sh`.

`bin/install.sh` does both of the next two steps. To do them by hand, symlink the hook. Then merge
[`templates/vcs-guard.settings.json`](templates/vcs-guard.settings.json) into the project's
`.claude/settings.json`. That file has no include mechanism, so merge each key by hand. The
fragment holds three parts:

| Key | What it adds |
|---|---|
| `permissions.deny` | `gh`, a force-push, and `--no-verify` at the start of a command |
| `hooks.PreToolUse` | `vcs-guard.sh`, on the `Bash` matcher |
| `hooks.SessionStart` | `check-local-credentials.sh`. See the next section |

```bash
mkdir -p .claude/hooks
cd .claude/hooks
ln -s ../agent-standards/hooks/vcs-guard.sh vcs-guard.sh
ln -s ../agent-standards/hooks/check-local-credentials.sh check-local-credentials.sh
```

Add a project-specific deny entry, such as `Bash(tofu destroy*)`, next to the shared ones.
`check-wiring.sh` warns at session start when `.claude/settings.json` does not register
`vcs-guard.sh`. Its `--ci` mode fails the job.

The auto mode classifier never reads an `autoMode` block from a project's settings files. See
[the auto mode page](docs/Topics/Auto-Mode.md) for the user-level rules that go with this hook.

### Session-start credential check (recommended)

`hooks/check-local-credentials.sh` reads `.claude/settings.local.json` in each worktree of the
repo. It warns when one of these patterns matches: `AWS_SECRET_ACCESS_KEY`,
`AWS_ACCESS_KEY_ID`, `PVEAPIToken=`, or `pveum user token add` or `remove`. The warning names
each file. It never prints the value. It is silent on a clean repo, and it always exits 0.

A secret gets into that file when someone approves a command with a literal secret, and picks
the "for all later sessions" option. [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints) has the rule that
stops it. Symlink and register the hook as the earlier section shows.

**Skills and commands:** `bin/install.sh` links every skill directory and every slash command
into `.claude/skills/` and `.claude/commands/`, except `port-to-sw-agents`. To link one by
hand, symlink the *directory*, not just `SKILL.md`. Claude Code discovers a skill by its
containing folder. A skill whose earlier "Needs" column does not match this project does
nothing useful:

```bash
cd .claude/skills
ln -s ../agent-standards/skills/resolve-pr-conflicts resolve-pr-conflicts
ln -s ../agent-standards/skills/issue-triage issue-triage
```

### Tree-sync check (recommended)

`tools/git/lint-tree-sync.sh` fails when the working tree and the index disagree about a
submodule or a symlink. It does two checks:

| Check | Fails when | Fix it prints |
|---|---|---|
| Submodule checkout | A submodule's `HEAD` is not the gitlink in the index. Or a submodule is not initialised. Or a gitlink has a merge conflict | `git submodule update --init <path>`, or `git add <path>` for a pin you mean to ship |
| Tracked symlinks | A tracked symlink points at a path that does not exist | The submodule update, when the target is inside a submodule |

A staged pin bump passes. After `git add <path>`, the index and the checkout agree.

Run it at commit time, not only at session start. `hooks/check-wiring.sh` runs once per
session, and it only looks under `.claude/`. A merge that stages a newer pin for this
submodule keeps the old checkout. Each link to a file that the new pin added then dangles. The
first hook step that opens one fails with an error that does not name the cause. This happened
on 2026-09-23 with `bin/lint-prose-quality.php`.

Symlink it into the project's `bin/`:

```bash
ln -s ../.claude/agent-standards/tools/git/lint-tree-sync.sh bin/lint-tree-sync.sh
```

**Guard the hook step.** The link to the script is also a link into this submodule. When the
checkout is older than the commit that added the script, that link dangles too. The hook then
fails with `No such file or directory`, which names no fix. Make the step look for the script
first:

```bash
if [ -e bin/lint-tree-sync.sh ]; then
    ./bin/lint-tree-sync.sh
else
    echo "bin/lint-tree-sync.sh dangles: run 'git submodule update --init .claude/agent-standards'" >&2
    exit 1
fi
```

**In CI**, a job can check out only some submodules. Set `TREE_SYNC_ALLOW_UNINITIALISED=1` in
that job. Each submodule that is not initialised then gives a note, not a failure. A checkout
that differs from its pin still fails. A symlink into a submodule that the job skipped still
fails too.

### Enforce the version control rules in the pipeline (recommended)

A hook only asks. `hooks/vcs-guard.sh` reads `Bash` commands. It never sees a pull request
that a session opens through the Forgejo Model Context Protocol (MCP) tool, or a body typed
into the web page. A rule that only a hook enforces has a gap. The pipeline reads what reached
the forge, so the pipeline closes the gap.

This checklist is the pipeline half of [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints).
`Grey.ooo/Infrastructure` is the first project to adopt every row.

| Rule | Script | Reads | Where it runs |
|---|---|---|---|
| No AI attribution in a commit message | `scripts/check-commit-attribution.sh` | Each commit in `origin/main..HEAD` | A push job. Needs `fetch-depth: 0` |
| No AI attribution in a pull request body or a comment | `scripts/check-text-attribution.sh` | The body from the API | `.github/workflows/lint-tracker-prose.yml`, on `pull_request_target` and `issue_comment` |
| ASD-STE100 prose in a pull request body or a comment | `bin/lint-prose.sh` | The same body | The same workflow |
| ASD-STE100 prose in the files a change adds | `bin/lint-prose-quality.php --base origin/main` | The diff | A push job |
| The branch name is `<type>/<short-description>` | The project's `scripts/lint-branch-name.sh` | The branch name | A push job |
| A submodule pin moves forward | `scripts/check-submodule-pin-direction.sh` | The gitlinks in the diff | A push job. The job must check out the submodules, or the script skips them |
| The wiring, the tracked SVG files, and the tree | `hooks/check-wiring.sh --ci`, `bin/lint-svg.sh`, `bin/lint-tree-sync.sh` | The checkout | A push job |

Symlink each script into the project's `scripts/`, the same way as the other tools. The scripts
find the repo root from their own path, and `check-*-attribution.sh` source
`scripts/lib-attribution-pattern.sh`, so link that file too. Copy `lint-tracker-prose.yml`.
It is not a reusable workflow, so each project keeps its own `on:` block.

**Make each check a required status.** A check that nobody requires is advice. Add each job's
status to the project's branch protection. Read the exact name from a live run first. The name
is `<workflow> / <job> (<event>)`. A renamed job drops out of the rule without an error.

**Test each check before you rely on it.** Push a branch that breaks the rule on purpose, and
watch the job fail. A job that passes on a bad input proves nothing.

## Install and update

`bin/install.sh` is the one place that says what "installed" means. It manages the recommended
baseline: the three hook symlinks, the `bin/ward-table.sh` and `bin/find-triage-loop.sh` symlinks that `triage-loop` runs, the copy of `check-wiring.sh`, the entries in
`.claude/settings.json` from `templates/vcs-guard.settings.json` and
`templates/wiring.settings.json`, the skill and command symlinks, and the stamp. The Vale lint,
the task-list hook, and the language and framework layers stay manual. Each has its own section
earlier in this file.

| Command | Does |
|---|---|
| `.claude/agent-standards/bin/install.sh` | Makes the install match. Safe to run again. It leaves a file it does not own alone, keeps every settings key the project owns, and reports a real file where a symlink belongs |
| `.claude/agent-standards/bin/install.sh --check` | Lists each difference, changes nothing, and exits 1 when it finds one |

`.claude/agent-standards.stamp` holds the submodule commit that the last install matched.
Commit it with the project.

To update, bump the submodule, run the installer, and commit both:

```bash
git -C .claude/agent-standards pull origin main
.claude/agent-standards/bin/install.sh
git add .claude/agent-standards .claude
git commit -m "Bump agent-standards"
```

Three checks catch an update that skipped the installer. Each one reads `install.sh --check`.
It names every file that changed between the stamp and the new pin, so a new skill or hook
does not go unseen.

| Where | What happens |
|---|---|
| Session start, through `check-wiring.sh` | A status warning with the list of changed files. It orders no change to `.claude/`, and Claude asks no question about it. Only the `/triage-loop` wiring gate and a person run the installer |
| A `git commit` or `git push`, through `vcs-guard.sh` | A refusal, until the install matches |
| CI, through `check-wiring.sh --ci` | A failed job |

### Automatic updates (opt-in, off by default)

A project can let the session-start hook update agent-standards on its own. Create the file
`.claude/agent-standards.conf` and commit it. Every checkout and every worktree then shares
the opt-in.

```text
auto-update=true
```

| Setting | Value |
|---|---|
| Key | `auto-update` |
| On | `true`, `on`, `yes`, or `1` |
| Default | Off. No file, no key, or any other value means off |

When the flag is on, `check-wiring.sh` does these steps at session start:

1. It fetches the submodule.
2. It moves the pin forward to the newest upstream commit.
3. It runs `bin/install.sh`.
4. It prints one line that says what changed and that a person must commit it.

**The pin moves with no review.** A project with the flag follows upstream. Any new hook,
skill, or rule takes effect at the next session. Turn the flag on only for a project that
accepts this.

The hook changes the working tree only. It never commits and never pushes. The changed pin,
the stamp, and `.claude/` stay uncommitted until a person commits them.

The hook stops with one printed line, and changes nothing, in these cases:

| Case | Why |
|---|---|
| The checkout has uncommitted changes | The update must not mix with other work. This includes the result of an earlier automatic update |
| The fetch fails | The hook cannot find the newest upstream commit |
| The pin is not behind upstream | A local commit in the submodule makes it more than a plain update |
| A file blocks the installer | A real file sits where a symlink belongs. The installer never overwrites it |
| The installer fails | The hook puts the pin back |

After a stop, the normal drift warning shows as usual. `check-wiring.sh --ci` never updates.
`hooks/check-wiring.test.sh` tests both the on and the off case.

## Scope

The universal layer assumes only three things. The first is git plus Forgejo
(`git.grey.ooo`, canonical), reached through the `vcs` binary. The second is `act`-reproducible CI defined under `.github/workflows/`. The
third is Docker on the host for one-off tooling (see `docs/Topics/Tooling.md`). That is true for any Grey.ooo repo, regardless of
language. Anything more specific, such as Composer, `php bin/console`, PHPUnit and coverage
gates, or AssetMapper and Twig, belongs in the `languages/`/`frameworks/` layers described
earlier, imported only where it applies.
