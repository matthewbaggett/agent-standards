# Changelog

Each entry names a change that asks a consuming project to act. Entries run newest first. A
change that needs no action in a project does not appear here.

After you bump the submodule, read each entry newer than your last bump. Then run
`.claude/agent-standards/bin/install.sh`.

## 2026-12-26 - The hourly run opens a pull request in a consumer with no restamp job

**Action:** review and merge the pull request from `fix/restamp-agent-standards` when your project
gets one. Add the project to `local.restamp_repos` in `keys/restamp.tf` of Infrastructure first.
To decline, close the pull request. The run does not open a second one.

## 2026-12-26 - The hourly check names each consumer that it cannot read

**Action:** none. A consumer that the token cannot read now has the verdict `unreadable` in the
sweep. The hourly check prints its name, and that line does not fail the run.

## 2026-12-26 - The `preview` role keeps a local copy of the trunk running

**Action:** none unless you want one. To use it, add a session with `role: preview` to
`.claude/dev-session.yaml`, and put the install, build, and serve commands in its notes.

## 2026-12-26 - The janitor clears waiting sessions and asks through the metatron

**Action:** read your `grants.sweep` words again. A janitor with a grant now archives a clean
session with no nudge. It also files a step that waits for the user as an issue, then clears the
session. In auto mode, add `mcp__ccd_session_mgmt__archive_session` to `permissions.allow`.

## 2026-12-25 - The `sweeper` role is now the `janitor`

**Action:** remove the dead links `.claude/skills/dev-sweeper` and
`.claude/commands/dev-sweeper.md`, then run `install.sh` to link `dev-janitor`. In
`.claude/dev-session.yaml`, change `role: sweeper` and `brief: sweeper` to `janitor`. The checker
still accepts the old name. The grant key stays `grants.sweep`.

## 2026-12-25 - Only the metatron starts a conversation with the user

**Action:** find each rule in your own `CLAUDE.md` that tells a session to ask the user with a
button, such as a rule for a secret or a grant. Change it so a turn that the user did not start
sends the question to the metatron.

A session may still answer a message that the user typed into it. See *Talking to the user* in
`CLAUDE.md`.

## 2026-12-25 - The docs and skills name `vcs` for forge and git work

**Action: optional.** A link to `VCS.md#tea-vs-fj-forgejo-cli` now breaks. Point it to
`VCS.md#vcs-first-the-command-for-each-task`. The auto mode template now names `vcs`. Copy the
new lines into `~/.claude/settings.json` if you use the old ones.

## 2026-12-25 - The prose lint retries the grammar download

**No action.** `lint-prose-quality.php` tries `vale sync` up to three times before it stops.

## 2026-12-25 - The prose lint fetches the grammars that `vcs vale` needs

**Action:** let the machine download one file for each language. The Vale in `vcs` builds in no code grammar. When one is
missing, `lint-prose-quality.php` runs `vale sync`, which fetches it from the Vale releases on
GitHub. Set `VALE_GRAMMARS_URL` to use a mirror. The files go to `config/grammars` under your
`StylesPath`. Add that path to `.gitignore` if your `StylesPath` is outside the submodule.

The newer Vale reads a sentence that runs over several comment lines as one sentence. It can
find long sentences that passed before. Regenerate your baseline if you keep one.

## 2026-12-25 - `/need-your-input` is now `/unblock`

**Action.** After the bump, delete the two old links, then run
`.claude/agent-standards/bin/install.sh`. The old links are `.claude/skills/need-your-input` and
`.claude/commands/need-your-input.md`. The script links `skills/unblock` and
`commands/unblock.md`, and it removes no link by itself. The skill now shows each picture the
user must see before it asks.

## 2026-12-25 - The inclusive check runs `vcs lexi` first

**Action: optional.** A `lexi` on `PATH` no longer wins over `vcs lexi`. To keep one binary of
your own, set `LEXI_BIN` to it.

## 2026-12-25 - The self-test flags an old `vcs` pin

**Action:** check the `vcs` pin in `mise.toml`. The session start self-test now asks for a fix
when the pin is older than the pin of agent-standards. A pin in the plain string form counts
too. A project with a pin from before the full-auto rule also needs this submodule bump, or its
standing loops still stop to ask.

## 2026-12-25 - A metatron asks the user for the sessions that must not block

**Action: run `.claude/agent-standards/bin/install.sh`** to link `bin/metatron.sh` and the
`/dev-metatron` skill. A room that wants the role copies the `metatron` entry from
`templates/dev-session.yaml`. A project with its own `briefs.md` adds the `Role metatron`
section. Standing loops now record a question and send it on, where they posted it on the issue
only.

## 2026-12-25 - The merger of a room runs in full auto

**Action:** check `grants.merge_queue` in the room file. With that grant, the merger merges
with no ask. That includes migrations, sign-in paths, billing, credit, and deploy code, after
a second review. A red `schedule` run no longer stops it. Remove the grant to keep the merger
off.

## 2026-12-25 - A sweeper role clears the stopped sessions of a room

**Action: optional.** `/dev-sweeper` is the skill of a new `sweeper` role. To run one, run
`.claude/agent-standards/bin/install.sh`. Then copy the `sweeper` entry from
`templates/dev-session.yaml` into your room file. It only reports until the room file holds
`grants.sweep` with your own words. A project with its own copy of `briefs.md` must add the
`Role sweeper` section, and the placeholders `sweep_grant` and `stopped_after`.

## 2026-12-25 - A red pull request no longer fails the hourly checks

**Action:** check each caller of `bin/hourly-qc.sh`. A red or conflicted pull request now prints
its line and exits 0. A caller that reads only the exit code misses it. Read the printed lines.
Each other finding, and each failed call, still exits 1.

## 2026-12-24 - The attach script runs through the vcs binary

**Action:** check your title text. `vcs-attach.sh` now runs `vcs attach`. A title that fails
the prose lint exits 65 and sends nothing. `VCS_TOKEN` now wins over the `tea` login. The
script no longer reads `FORGEJO_CURL`.

## 2026-12-24 - The feedback script runs through the vcs binary

**Action:** check your sign-in. `vcs-feedback.sh` now runs `vcs pr feedback`. It reads
`$VCS_TOKEN`, then the `tea` login of the host. It no longer reads `~/.netrc` or
`$FORGEJO_TOKEN`, and it does not call `gh`. A row of `list` has two more columns at the end:
the review thread and resolved.

## 2026-12-23 - The loop finder leaves out the failure-triage loop

**No action.** `bin/find-triage-loop.sh` no longer treats a session named `failure-triage loop`
as the triage loop.

## 2026-12-23 - The standing loops run in full auto

**Action:** check your gates. `triage-loop`, `pr-patrol`, and `failure-triage` now commit, push, open a
pull request, and mark it ready with no question. This holds also in a repo that declares no
mode. A merge still needs a yes. To gate a step, write the rule in your `CLAUDE.md`.
Sessions also retitle themselves at start, and on each change of task.

## 2026-12-23 - Sessions follow a pull request to the merge, then archive

**No action.** A session now watches its pull request with `vcs` until it merges or closes. Then
it checks the issue and `main`, runs `/all-good`, and archives itself. Sessions also look in
`vcs` before they use any other tool.

## 2026-12-23 - The preflight asks for no fj or tea on a host with vcs

**No action.** On a host with `vcs` on `PATH`, the session start check no longer reports a
missing `fj` or `tea`, or a missing login of the two. It still reports a missing `jq`. A host
with no `vcs` gets the same faults as before.

## 2026-12-22 - New words in the comments of two linked scripts

**No action.** A project that links `lint-prose-quality.php` or `check-dev-session.py` gets
fewer findings from its full prose lint.

## 2026-12-22 - The two workflow copies can fetch their actions from a mirror

**Action.** Only for a project whose runner fetches its actions from a mirror, not from
github.com. Write the address of the mirror in `.claude/actions-url`, for example
`https://git.grey.ooo`. Then run `.claude/agent-standards/bin/install.sh`. It writes that address
into `.github/workflows/restamp-agent-standards.yml` and
`.github/workflows/check-agent-standards-wiring.yml`. A project with no such file needs to do
nothing. See [Consumers.md](docs/Topics/Consumers.md#fetch-the-actions-of-the-two-workflows-from-a-mirror).

## 2026-12-13 - New skill for what waits on the user

**Action.** Run `.claude/agent-standards/bin/install.sh` after the bump. It links the new skill
`skills/need-your-input` and its command `commands/need-your-input.md`. Add nothing else.

## 2026-12-04 - New skill for topic status reports

**Action.** Run `.claude/agent-standards/bin/install.sh` after the bump. It links the new skill
`skills/tell-me-about-it` and its command `commands/tell-me-about-it.md`. Name your tracker
command and your environment status addresses in your `CLAUDE.md`, because the skill reads
them from there. Add nothing else.

## 2026-12-01 - The prose hook reads code comments, with the same engine as the pipeline

**Action.** Copy the `prose` step and the new `vcs-vale` step of `templates/hk.pkl` into your
`hk.pkl`. The `prose` step now lints the staged code files (`*.php`, `*.js`, `*.mjs`, `*.cjs`,
`*.ts`, `*.go`, `*.py`, `*.rb`) with `--code`, as CI does. The `vcs-vale` step fails when vcs has
no `vale` verb (before v0.0.12). Before this change, a code comment that broke the prose rules
passed the hook and failed in CI. A `vale` binary on `PATH` also read comments differently from
`vcs vale`.

## 2026-11-30 - The prose lint can run through the vcs binary

**No action.** `tools/vale/lint-prose.sh` and `tools/vale/lint-prose-quality.php` run Vale as
`vcs vale` when the vcs binary has that verb (v0.0.12 and later). `tools/alex/run-alex.sh` runs
the inclusive-language check as `vcs lexi` when no `lexi` binary exists and vcs has that verb
(v0.0.11 and later). An older vcs fails the probe, and each script uses the `vale` binary or
alex, as before. A CI image that ships vcs needs no separate vale, alex, or Node.

## 2026-11-29 - /status-of-the-room prints a features table

**No action.** `/status-of-the-room` gains step 2c. It reviews each feature that the room
started, and puts it in one state: `finished`, `in flight` or `stalled`. It reads the live pull
request status, and proves a merge with `git merge-base --is-ancestor`. The report and the tick
of `/dev-session` now print the features table.

## 2026-11-28 - /dev-with-me starts a coworking session

**Action: run `.claude/agent-standards/bin/install.sh`.** It links the new skill and the new
command. `/dev-with-me <topic>` brings up the app for a worktree, opens it in the browser pane,
and changes it with the user in small steps. A test chaser session runs the suites. The skill
holds each commit until the user ends the work. A project adds a topic file that names
its server, its watchers, its database, and its sign-in.

## 2026-11-27 - /latest-latest bumps the pin and proves the install

**Action: run `.claude/agent-standards/bin/install.sh`.** It links the new skill and the new
command. `/latest-latest` is the other half of `/self-check`. `/self-check` reads the wiring and
judges it. The new skill makes it whole. It fast-forwards `main`. It proves the pin moves
forward, then moves it. It copies each missing tool pin into the project's own `mise.toml`. It
runs the installer. It proves the result with `check-wiring.sh --ci`. Then it commits the bump
on a branch and opens the pull request. `/latest-latest check` only reads.

A project on a pin older than `1d45b41` needs the `vcs` tool pin before any write script works.
The skill does that step. Read the version from `.claude/agent-standards/mise.toml`, because
`templates/mise.toml` does not name it yet.

## 2026-11-24 - /feedback-fetcher joins /pr-patrol

**Action: run `.claude/agent-standards/bin/install.sh`.** It links the new skill, the new
command, and `bin/vcs-feedback.sh`. `/pr-patrol` now runs `/feedback-fetcher once` at the end of
each pass. The skill finds new comments, reviews, and requests for changes on open PRs, on
Forgejo and on GitHub. It tells the owner session. It pushes and replies only after the user
agrees. `/dev-session` has a new step 11 in its tick, a `FEEDBACK` line, and rule 16 in its
common brief. Rebuild the briefs of a room from `briefs.md` to pick up rule 16. The
`.claude/parallel-skills.conf` list needs no change.

## 2026-11-18 - /dev-session names one owner for a shared screen

**Action: a room that uses a shared device with a screen adds a session with
`role: screen-owner`.** Write its brief in a `## Role screen-owner` section of `briefs.md`.
`/dev-session` has a new rule 22. Other sessions ask the owner before they switch the console,
start a login, or change the sound or the backlight. The cycle of an exercise is in
`docs/Topics/Shared-Test-Device.md`. A room with no shared screen does nothing.

## 2026-11-18 - A project can own a copy of a shared file

**No action.** A project that must change one shared skill, command, hook, or bin script can
now keep a real copy. It lists the path and a reason in `.claude/own-copies`. `bin/install.sh`
never links or overwrites a listed path, and the wiring check passes for it. A real file that
the list does not name still fails. See the README, *A project can own a copy*.

## 2026-11-17 - The merge script can run a merge that fixes the wiring

**No action.** `vcs-merge.sh` used to refuse a merge of main when the wiring check failed. The
branch could lack the skill links that main had just gained, so the script refused the merge
that adds them. Now, when the check fails and the tree is clean, the script runs the merge, then runs the
check on the result. It keeps the merge only when the check passes. Otherwise it puts the branch
back. `--continue` now runs the wiring check. The refusal of `--no-verify` is the same.

## 2026-11-15 - /dev-merger is the merge queue

**Action: run `.claude/agent-standards/bin/install.sh`.** The installer links the new skill
`dev-merger` and its command. The `merge-queue` role of `/dev-session` now runs `/dev-merger`.
A room that has no merge queue changes nothing. The merger is off by default. A room that
already has a `merge-queue` session must now set `merger.enabled: true` in the room file, or the
session no longer starts. It also needs `grants.merge_queue` in the user's own words. A merge
queue that ran before no longer merges while any workflow on `main` fails. See
[Dev-Session.md](docs/Topics/Dev-Session.md#the-merger).

## 2026-11-14 - /dev-task routes a task

**Action: run `.claude/agent-standards/bin/install.sh`.** The installer links the new skill
`dev-task` and its command. `/dev-task <task>` is part of the `/dev-session` suite. It finds a
session to take the task, or starts one. It finds or files the issue, links it to the owner, and
reports. It needs the room file that `/dev-session` uses.

## 2026-11-14 - /dev-session runs a room of sessions

**Action: run `.claude/agent-standards/bin/install.sh`, then write a room file.** The installer
links the skills `dev-session`, `dev-session-stop` and `status-of-the-room`, their commands, and
`bin/check-dev-session.py`. The skill does nothing until a project copies
`templates/dev-session.yaml` to `.claude/dev-session.yaml` and fills it in. Juniors and merging
need a `grants` entry that holds the user's own words. See
[Dev-Session.md](docs/Topics/Dev-Session.md).

## 2026-11-12 - a script uploads a package

**Action: run `.claude/agent-standards/bin/install.sh`.** The new `vcs-package.sh` uploads a file
to the generic package registry of the repo's owner. It scopes the owner, the type, and the
names, never replaces a version, and reports old versions that need cleanup. The guard now
refuses a direct `curl` write to `/api/packages/` and names the script. The installer links
both names.

## 2026-11-15 - dev-session gets a heavy-job queue wrapper

**Action: optional.** `skills/dev-session/heavy-job.sh` queues heavy jobs, such as a build or a
test run, on one lock. It names the build folder after the repo and finds every worktree of it.
It runs on Linux and macOS. A project with a small machine names it in `heavy_wrapper` and in
`limits` of its room file. The room checker stays at `bin/check-dev-session.py`.

## 2026-11-11 - the patrol marks a pull request it heals

**Action: run `.claude/agent-standards/bin/install.sh`.** `/pr-patrol` now puts a red
`➕healing` label on a PR while a worker heals it. It takes the label off when the PR is green
and mergeable, when the heal stops, or when no live worker owns it. The installer links the new
`bin/vcs-heal-label.sh`. The script makes the label when the repo has none.

## 2026-11-04 - late checklists start in a new worktree

**Action: required.** The SessionStart entry for `run-late-checklists.sh` is now a short command
that repairs a dangling hook link before it runs the hook, and says so when it cannot. The
runner also finds the skill in the checkout where the hook ran, so `claude -p "/<cadence>-qc"` no
longer fails with `Unknown command`. Bump the submodule, then run
`.claude/agent-standards/bin/install.sh`. The installer replaces the old entry.

## 2026-11-03 - a full commit hash passes the prose lint

**Action: optional.** The Vale `Readability` rules now skip a full 40-character commit hash in
Markdown. A park line for a pull request can name the head hash with no backticks. Bump the
submodule to get it.

## 2026-11-02 - verify the git hooks work

**Action: run `.claude/agent-standards/bin/install.sh`.** It now runs `bin/check-git-hooks.sh`
and warns when `pre-commit` or `pre-push` is missing, or cannot start.

A lint or test failure on CI means a hook did not run. Installed hooks are per clone, so a new
clone or machine has none. `/weekly-qc` Phase 8b and `/self-check` Step 4a run the same check.
The fix is `mise install && mise run hooks`.

## 2026-11-01 - test performance guidance

**Action: optional.** Read [Test-Performance.md](docs/Topics/Test-Performance.md) before a speed
pass on a project's tests.

It covers PHPUnit and ParaTest, Playwright, and Panther. The biggest gain in two projects was to
stop rebuilding the database for each test and to put SQLite files on a `tmpfs`.

## 2026-10-26 - workteam runs many repos

**Action: optional.** Run `.claude/agent-standards/bin/install.sh` to link `/workteam`.

The skill runs a mass-development effort across many repos from one meta session. The installer
links it with the other skills. See [Meta-Project-Workteam.md](docs/Topics/Meta-Project-Workteam.md).

## 2026-10-24 - hk and mise run the git hooks

**Action: recommended.** Lint each commit and test each push with hk and mise.

| Step | Command |
|---|---|
| Copy the hook config | `cp .claude/agent-standards/templates/hk.pkl hk.pkl` |
| Merge the tool pins | Add the entries of `templates/mise.toml` to `mise.toml` |
| Choose the pre-push test command | Edit `hk.pkl`. Run only the tests that cover the changed files |
| Install | `mise install`, then `mise run hooks` |

`pre-commit` runs ShellCheck, markdownlint, and the prose lint on the staged files.
`pre-push` runs the unit tests that cover the changed paths.

Until the project adds `hk.pkl`, each session prints a note at start. The note never fails
`--ci`. See [Git-Hooks-hk.md](docs/Topics/Git-Hooks-hk.md) for the full steps.
