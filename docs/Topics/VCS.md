# Version Control

How we use git in this repo: what's expected when committing, branching, and opening a pull
request. These are the working rules — some are hard constraints, noted inline.

**Forgejo at `git.grey.ooo` is canonical — code, issues, PRs, and CI all live there.** GitHub
is a read-only mirror kept for visibility only. Never treat it as a source of truth, and never
push to it, comment on it, or open issues/PRs against it.

## Ground rules (hard constraints)

- **Commit/push permission follows the active [working agreement
  mode](#working-agreement-mode).** In the default **ask-permission mode**, do not run
  `git commit` or `git push` until the author of the change has explicitly asked for it —
  staging and drafting a commit message on request is fine, committing on your own
  initiative is not. In **PR mode**, intermediate commits, pushes, opening the draft PR, and
  updating it are automatic within the scope of the task. Nothing else in this document is
  relaxed.
- **No AI attribution in commit messages.** Do not add `Co-Authored-By: Claude`,
  "Generated with Claude Code", or any similar trailer or line. Commit messages describe the
  change, nothing else.
- **Use `tea`, never `gh` — for everything, not just PRs.** Forgejo is the source of truth
  for code, issues, PRs, *and* CI run state. The `gh` CLI talks to the GitHub mirror, which
  can silently show stale or absent data (mirrored CI doesn't run there). It must not be
  used, not even read-only. If a task seems to need `gh`, that's a sign to reach for `tea`
  instead, not a reason to make an exception.
- **Don't commit secrets.** `.env` carries dev defaults. Real secrets belong in `.env.local`
  or the deploy host's `prod.env`, never in a tracked file.

## Working agreement mode

Every repo runs in one of two modes, and the mode decides how much of the commit → push →
PR path happens without stopping to ask first. **Ask-permission mode is the default.** A
repo opts into PR mode by saying so in its own `CLAUDE.md` — that's a repo-specific choice,
not something this shared file decides, so it lives in the consuming repo's prose (or a
table, per this file's own [documentation-style
convention](CLAUDE.md#documentation-style--compact-and-information-dense)), not here. No
declaration means ask-permission mode.

| | Ask-permission mode (default) | PR mode |
|---|---|---|
| Intermediate commits | Ask before every `git commit` | Automatic |
| Pushing the branch | Ask before every `git push` | Automatic, once there's something to share |
| Opening the PR | Ask | Automatic — opened as **draft** (see [Work in progress](#work-in-progress--mark-wip-until-all-green-and-mergeable)) |
| Watching CI, fixing red checks | As directed | Autonomous — watch to green, fix failures, push fixes |
| Updating the PR | Ask before any push | Automatic — **update, never force-push**, over what's there |
| Marking the PR ready (dropping `WIP:`) | Ask | Automatic, once all-green *and* mergeable hold together |
| Returning a ready PR to draft for rework | Ask | Automatic, the moment rework (not a quick fix) is identified — see [Sending a PR back to draft](#sending-a-ready-pr-back-to-draft--rework-isnt-a-quick-fix) |
| Merging | Ask, or offer automerge on small/low-risk PRs | Same as ask-permission mode — the mode does not automate merging |

**PR mode relaxes exactly one thing: per-action confirmation on commit, push, opening the
draft, updating it, and marking it ready.** Everything else in this document still applies in
full — branch naming, commit message style, the quality gate, screenshot/video evidence,
claiming work in flight, the `--no-verify`/force-push prohibitions, and the automerge-offer
rule. The task itself ("work this as a PR") is the standing permission for those five steps.
It is not a blanket permission for anything else.

**Force-push is off the table in both modes, always.** "Update the PR" means new commits on
top of what's already pushed — never `git push --force` to rewrite history a reviewer or CI
has already seen. PR mode automates *that* it pushes, not *how*.

**Merging is never automated by the mode.** Reaching all-green-and-mergeable in PR mode
authorizes marking the PR ready, not merging it — merge still follows the existing rule:
offer automerge via a button on small, low-risk PRs, and always get a human merge on anything
substantial (a multi-file feature, a migration, anything touching auth/security/billing),
mode or no mode.

## Before you commit

The checklist first, because the detail below is long and the order matters. Everything
here is expanded further down. This is the part worth having in front of you.

- [ ] **The branch name conforms** — `<type>/<short-description>`, and a tool-generated
      `claude/<slug>` gets renamed rather than excused.
- [ ] **The diff is the task and nothing else.** `git status`, then stash or re-home
      anything that wandered in. One compact change per commit.
- [ ] **No gitlink moved that you did not mean to move.** A submodule pin can go
      *backwards* through a clean merge without conflicting — see
      [Submodule pins go backwards silently](#submodule-pins-go-backwards-silently).
- [ ] **Classify the diff before deciding what to run** — pipe it through the repo's
      docs-only classifier rather than eyeballing it, and let `false` win any doubt.
- [ ] **Run the checks the diff earns**, reduced by input and never by hope. The coverage
      gate is the one that does not reduce.
- [ ] **Lint what you touched** — YAML, Twig, `composer validate`, hadolint, actionlint,
      markdownlint. Each reads a knowable set of files. Skip one only when the diff
      misses all of them.
- [ ] **A linter passing is not the standard being met.** The written conventions — this
      file, and the project's `CLAUDE.md` — cover what a linter has no opinion about:
      how issues and pull requests are referenced, what a docs-only change may contain,
      whether prose should have been a table.
- [ ] **Reproduce the pipeline with `act`** for anything touching `.github/`, a
      Dockerfile, or a lockfile. A green local run is not a green CI run.
- [ ] **Say what you skipped and why.** "4 passed" when three checks never ran is a
      false green.
- [ ] **No secrets.** Real ones live in `.env.local` or on the deploy host, never in a
      tracked file.
- [ ] **The message describes the change** — imperative, capitalized, ≤72 characters, no
      AI-attribution trailers, and a body for the *why* when it is not obvious.
      Multi-line bodies go in a file and are passed with `-F`.
- [ ] **You have permission to commit** — asked for directly (ask-permission mode, the
      default), or standing for the task because it's being worked in PR mode. See
      [Working agreement mode](#working-agreement-mode).

Run this project's quality gate — the test suite plus whatever lints CI runs — before
committing. The concrete commands aren't fixed here: they're stated in the project's own root
`CLAUDE.md` as a "Quality gate" table (or a link to `docs/Topics/Testing.md`/`CI.md`), per this
repo's own [README.md, *Requirements on the consuming
project*](../../README.md#requirements-on-the-consuming-project). `/vcs-check` reads that table
and runs the whole gate at once.

**Aspire to full coverage under whatever test runner the stack uses** — treat a coverage drop
as a bug in the change, not a threshold to relax. PHP projects on this stack: ParaTest under a
100% gate is the target, with a vendored gate script to enforce it — see
[languages/php/CLAUDE.md](../../languages/php/CLAUDE.md#quality-gate-paratest--100-coverage).
The worked example below is that PHP/Symfony shape. A project on a different stack states the
equivalent commands in its own `CLAUDE.md` instead of following these literally.

```bash
composer test:coverage                              # ParaTest + 100% coverage gate (PHP example)
composer validate --strict --no-check-publish       # composer.json is well-formed
php bin/console lint:yaml config --parse-tags        # YAML config parses
php bin/console lint:twig templates                  # only if the project renders Twig
actionlint                                          # the workflows themselves parse
```

`composer test:coverage` runs the suite under coverage and fails if it drops below the gate —
`bin/coverage-gate.php`, vendored in this repo at `languages/php/bin/coverage-gate.php` rather
than written per project. `composer test` is the faster no-coverage run for the inner loop.

### Scope the gate to the diff

A full gate on a one-line change is minutes of waiting for checks that could not have
noticed it. Skip what the branch cannot have broken — but **reduce by input, never by
hope**: a check may be dropped only when you can name the files it reads and show
`git diff --name-only main...HEAD` (plus anything uncommitted) touches none of them.
"It's probably fine" is not that.

| Check | Reads | So run it when the diff touches |
|---|---|---|
| `composer validate` | `composer.json`, `composer.lock` | either of those |
| `lint:yaml config` | `config/**/*.{yaml,yml}` | any of them |
| `lint:twig templates` (only if the project renders Twig) | `templates/**/*.twig` | any of them |
| `hadolint` | `**/Dockerfile*` | any of them |
| `actionlint` | `.github/workflows/**` | any of them |
| `composer test:coverage` | everything the app loads | anything outside docs (see below) |

**The coverage gate is the one that does not reduce.** 100% is a property of the whole
suite, not of the files you edited: a change in `src/` is exercised by whichever tests
happen to reach it, and a template edit can break any functional test that renders it, so
there is no subset whose green proves the gate. `--filter`-ing to the obvious tests is a
fast signal while you iterate, not a substitute — the full run still has to pass once
before you commit.

The exception is a **docs-only diff** — nothing outside `docs/`, `*.md` and images. There
the suite has no input at all, so the gate is the branch-name lint and nothing else. That
is the same boundary as [`[skip ci]`](#skipping-ci-on-docs-only-changes), and it is drawn
the same way: a diff that mixes docs with any code, config or workflow change is not
docs-only, however docs-like it looks.

**Say what you skipped and why.** A summary reading "4 passed" when three checks never ran
is a false green. List the skipped ones with the reason (`hadolint — no Dockerfile in the
diff`), so the reader can disagree.

**Lint the workflows, not just the code.** `actionlint` (`brew install actionlint shellcheck`)
is the one check here that isn't language-specific — it applies to any repo with
`.github/workflows/`, which is all of them. A YAML linter can't stand in for it: a typo'd
`needs:`, a bad `${{ }}` expression, or a step referencing an output that no earlier step
sets is all *valid YAML*, so it parses clean and then fails on the runner. Install shellcheck
alongside it — actionlint shells out to it to check every `run:` block and silently skips
that half of its checks when it isn't on `PATH`.

Two caveats specific to us, since actionlint is written for GitHub and we run Forgejo:

- **Suppress in `.github/actionlint.yaml`, with a reason.** Some checks are true on GitHub's
  hosted runners and wrong here — the "action is too old" check fires on versions we pin
  deliberately because this Forgejo doesn't implement the newer API. Config lives in
  `paths.<glob>.ignore`, and every entry needs a comment saying which GitHub assumption it
  is that doesn't hold. "Inconvenient" is not a reason.
- **A clean actionlint run is not a green `act` run.** It checks the workflow files as text.
  It never executes them.

**Before pushing, reproduce the CI/CD pipeline locally with `act`.** `.github/workflows/*.yml`
defines the pipeline, but it runs on Forgejo Actions at `git.grey.ooo`, not GitHub — `act` runs
those same workflow files locally and is the closest thing to a guarantee before a push.
`/ci-local` wraps it. Treat "local checks pass" and "`act` passes" as two separate gates: a
green `composer test:coverage` run doesn't catch a broken Docker build, a bad secret reference,
or a job ordering issue that only shows up when the workflow actually runs — `act` does. Lean
on it instead of a push-and-watch loop.

Then review what you're about to record:

```bash
git status
git diff              # unstaged
git diff --staged     # staged
```

### Suggested git hooks (opt-in)

`git-hooks/pre-commit`, `git-hooks/pre-push`, and `git-hooks/pre-pr` are advisory checks a
person installs by hand, never something a session installs on its own. Installing a git hook
changes what runs on every future commit and push in the repo, for every worktree — that's a
standing behavior change, not a single action to approve once. See
[README.md's git-hooks entry](../../README.md) for what each script checks and how to install
them (`git-hooks/install.sh`).

**Advisory means advisory.** Every one of them exits 0 on its own. A finding is a printed
note, not a blocked commit or push. That's deliberate: a repo graduates one to a hard gate
(editing the script's own exit code, or wiring the equivalent check into CI) once it has
proven itself against real use, not on day one.

## Commit messages

Match the existing history (`git log --oneline`): a short, imperative, capitalized subject
line describing the change. If there is a related PR or issue, mention it.

```text
Add Traefik ingress planner (HTTP detection + hostname/label projection)
Require an organization before creating an application
Run local docker stack on port 7500
```

- Imperative mood ("Add", "Fix", "Remove"), not past tense.
- Keep the subject roughly ≤ 72 chars. No trailing period.
- Add a body (blank line, then prose or bullets) when the *why* isn't obvious from the
  subject. Explain intent and consequences, not a line-by-line diff.
- No AI-attribution trailers (see ground rules above).
- **Write multi-line bodies to a file and pass them by reference** — `git commit -F <file>`,
  `tea pulls create --description "$(cat <file>)"`. Inline heredocs and quoted `--description`
  strings break on apostrophes, backticks, and nested `$(...)`. A file sidesteps all of it.

### Skipping CI on docs-only changes

CI (`.github/workflows/ci.yml`) triggers on `push` and `pull_request`, so it fires even for
changes it can't meaningfully test. There are two ways to deal with that and they are **not**
interchangeable — one of them makes a PR unmergeable:

| The change | Do |
|---|---|
| A docs-only commit pushed to a branch with **no PR open** | Tag it **`[skip ci]`** (or `[ci skip]`) and no run queues |
| A docs-only **pull request** | **Let CI run.** It already attenuates itself — see below |

**`[skip ci]` on a PR head is a trap, and it is the expensive kind.** A skipped run is not a
green run: the checks sit *pending* rather than passing, so the PR can never satisfy
[Work in progress](#work-in-progress--mark-wip-until-all-green-and-mergeable), can never leave draft, and
if branch protection requires the checks it cannot merge at all. What you save is close to
nothing wherever `ci.yml` attenuates a docs-only run itself — classify the diff once, gate the
expensive jobs on the verdict, and what remains is the Markdown lint and seconds of runner
time. You skip a run that was going to be one lint, and pay for it with a PR nobody can merge.

- **Docs-only means `*.md`, `*.markdown` and `docs/**`, and nothing else.** `config/`,
  `templates/`, `.github/`, a `Makefile`, a lockfile are all code. A workflow file never
  qualifies however docs-like it looks, and neither does `.markdownlint.yaml` or
  `bin/lint-markdown.sh` — changing how the docs are linted is a pipeline change. **`false` is
  the safe answer and every uncertainty resolves to it:** guessing wrong towards docs-only
  ships untested code, guessing wrong the other way costs a pipeline that was going to run.
- **Where a repo ships a classifier, it decides — not your sense of what is significant.**
  In this one that is `scripts/docs-only-change.sh`, which CI's own `changes` job uses, so
  asking it gives exactly the verdict the pipeline will reach. Pipe a diff through it rather
  than eyeballing the file list:

  ```bash
  git diff --name-only main...HEAD | ./scripts/docs-only-change.sh    # true | false
  ```

  A repo without one applies the rule above by hand, and leans on `false` when unsure.

- **A submodule bump is code**, however prose-only the change inside it is. The parent repo
  sees a gitlink rather than a `*.md` path, and a submodule pointer can carry anything. A
  change to these standards therefore lands as two PRs: prose in the `agent-standards` repo,
  which can skip the draft, and the pointer bump in the consuming repo, which cannot.

- **It's checked on the pushed head commit** — put the tag on the tip of the push, not an
  earlier commit.
- **It won't leak into history — on a squash-merge repo.** There the PR title becomes the
  permanent subject (see [Merge style](#pull-requests)), so a `[skip ci]` in a branch commit
  disappears on merge. On a repo set to `merge` style, the branch's own commits (`[skip ci]`
  text included) persist in `main`'s history verbatim. Harmless, since the tag only affects
  whether CI queued on that push, not anything read from history afterwards.

## Branching

Work on a branch, never commit straight to `main`.

**The branch name is an invariant, not a creation-time choice.** Whatever branch you are on
must be named `<type>/<short-description>` — check this before starting work, not just when
creating a branch. Tooling (worktrees, IDE integrations) may drop you onto an auto-created
branch with a non-conforming name like `claude/<slug>`. That name does not get a pass for
being machine-generated. Rename it before doing anything else:

```bash
git branch -m <type>/<short-description>
```

To create a branch yourself:

```bash
git switch -c <type>/<short-description> main
```

Name branches `type/short-description` with a `/` separator. Common types: `feature/`,
`fix/`, `docs/`, `chore/`. Keep the description short and hyphenated
(e.g. `feature/traefik-http-ingestion`, `fix/org-required-before-app`).

### Submodule pins go backwards silently

**A long-lived branch drags every submodule pin back to where it forked, and the merge does
not conflict.** Nothing on the branch touched the gitlink, so from git's point of view only
one side moved — and a 3-way merge takes the side that moved. That side is the branch's,
which is *older*. No conflict, no marker, one line in a diff nobody reads.

This is not hypothetical: one merge of a long-lived feature branch reverted four gitlinks at
once, quietly un-shipping three separate standards changes across every repo that consumed
them. It survived review because a gitlink renders as a single opaque `-Subproject commit` /
`+Subproject commit` pair, and a reviewer reading a PR about something else has no reason to
resolve those hashes.

| | |
|---|---|
| **When it bites** | Merging `main` into a branch that forked before a pin moved — so, any branch that has been open a while |
| **Why it's invisible** | Only one side moved the gitlink, so there is nothing to conflict. The diff is two hashes with no dates, subjects or ordering |
| **Who it hits** | Every consumer of the submodule, not just the PR's author — shared standards and shared clients revert for everyone |

**Check before you commit a merge, not after it lands:**

```bash
git diff --name-only <base> HEAD -- <each submodule path>     # anything listed is a pin move
```

**A pin move is only correct when it goes forward.** Prove it rather than eyeballing the
hashes — inside the submodule, ask whether the new pin descends from the old one:

```bash
git -C <submodule> merge-base --is-ancestor <old> <new> && echo "forward" || echo "BACKWARDS"
```

- **Forward** — fine, that is an ordinary bump.
- **Backwards** — your merge reverted it. Restore the descendant. Fixing a pin your own merge
  regressed is finishing that merge, not a second change, so it belongs in the same commit.
- **Diverged** (neither is an ancestor of the other) — that is a real decision about which
  tree ships, and it is the author's, not yours. Stop and ask.

Two corollaries worth stating outright:

- **Resolving a submodule conflict by picking a side is almost always wrong.** `--ours` silently
  reverts whatever the other side shipped. `--theirs` silently reverts yours. Establish ancestry
  first. The descendant is the answer whenever one exists.
- **Never bundle a pin move with an unrelated change.** A gitlink moving inside a commit about
  test coverage is invisible in review and unattributable afterwards. Pin bumps are their own
  commit, ideally their own PR, with the submodule commits they bring named in the body.

### Session titles mirror the branch

A Claude Code desktop session is titled **`<ticket> <branch>`** — the branch it works on,
prefixed by the Forgejo index it belongs to as `#236` (issue) or `PR#241` (pull request).

| Situation | Title |
|---|---|
| Working an issue | `#236 fix/staging-production-collapse-guard` |
| PR is open for it | `PR#241 fix/staging-production-collapse-guard` |
| No ticket, or a sweep spanning many | `fix/prodcheck-sweep-compose-project` |

The PR index supersedes the issue index once a PR exists. With a dozen worktree sessions open
at once, the sidebar is the only view of all of them — an auto-title like "Sc issue triage"
repeats across sessions and doesn't say which branch the session will push, so a row can't be
matched to a worktree or a `tea` command without opening it.

- **Read the branch from git in the session's cwd.** A session's reported branch is often the
  *worktree directory name*, which routinely differs from the branch it has checked out
  (`determined-kalam-3d1822` sits on `fix/prodcheck-sweep-compose-project`).
- **Re-title as reality moves** — branch renamed (including a `claude/<slug>` renamed to
  conform), issue picked up, PR opened, work repointed at a different ticket.
- **A session cannot rename itself.** The rename tool refuses the session it is called from.
  Titles are corrected by whichever session notices, so fix stale sibling titles whenever you
  list sessions for any other reason.

## Pull requests

PRs merge into `main` and are the review gate. Use `tea` (Forgejo):

```bash
git push -u origin <branch>              # only with permission (see ground rules)
tea pulls create --base main             # add --title / --description, or it will prompt
```

**Offer automerge on small PRs, via a button, don't just enable it.** Once a PR is open, if
it's small in scope or impact — a docs tweak, a one-file fix, a dependency bump, anything
low-risk and easy to reason about — ask the author whether to turn on automerge, using an
actual choice control (e.g. `AskUserQuestion` or equivalent), not a yes/no buried in prose.
**Name the PR by its title, not just its number** — "enable automerge on #204 (Require
durable image/video evidence...)?", not "enable automerge on #204?" — a bare number forces
the author to go look it up before they can answer. Never enable it unasked, and never offer
it on something substantial (a multi-file feature, a migration, anything touching
auth/security/billing) — those get a human merge regardless of how green CI is.

**`tea` has no automerge command, and there is no shortcut around checking state first.**
`tea pulls merge` (`tea pulls --help` lists no `--auto`/`--when-checks-succeed` flag, checked
against tea 0.14.2) only performs an immediate merge — it cannot arm Forgejo's "merge once
checks succeed" toggle at all. Arming that toggle is a web-UI action (the PR page's merge-button
dropdown), not something to script through `tea` or `tea api` on a guess at an undocumented
field. Two traps that follow from this:

- **If the PR is already all-green and mergeable *right now*, don't arm automerge — merge
  directly.** Automerge is evaluated on the *next* status event (a check finishing), not
  retroactively against the PR's current state — arming it on a PR with nothing left to run can
  sit forever with nothing to trigger it. When you're already looking at an all-green,
  mergeable PR, `tea pulls merge <index>` (or the web UI) is both simpler and actually does
  something.
- **`tea pulls merge` on a PR that is already merged or closed fails with a generic `failed to
  merge PR, is it still open?`** — that is not a bug report to chase, it is `tea` saying exactly
  what happened: the PR isn't open any more (a human may have merged it in the UI while you were
  about to). Check `tea api '/repos/{owner}/{repo}/pulls/<index>'` → `.state`/`.merged` before
  troubleshooting a merge failure as if it were a permissions or API problem.

### A merged PR does not always close the issue it names

**`Closes #N` in a merge commit can silently fail to fire.** Confirmed across
several issues in one repo (`Someones.Computer` #1472, #1468, #1469, #1471,
\#1474, #1555): each had a PR merged into `main` — `git merge-base
--is-ancestor <sha> HEAD` true, the fix genuinely present — while the issue
itself stayed `open`. The timeline API's own `ref_action` for the closing
event read `"neutered"` rather than `"closed"` on more than one of them,
which is Forgejo's own word for "this reference should have closed the issue
and didn't."

**Before spawning a worker on an issue, check whether it is already fixed —
don't trust `open` alone.** A quick `git log --all --oneline --grep="#<N>"
-i` against the issue number finds a candidate commit fast. Confirm it with
`git merge-base --is-ancestor <sha> HEAD` before treating it as settled. This
is cheap compared to a worker re-discovering the same thing after a full
admission cycle — three separate issues in one ward round this way each cost
under two minutes to close for the record, versus the 90k–220k tokens a
background worker spends reaching the same conclusion.

When you find one, close it yourself with a comment naming the commit and
this quirk, rather than leaving it for the next sweep to rediscover:

```bash
git merge-base --is-ancestor <sha> HEAD && echo forward
tea comments add <idx> "Already resolved — commit <sha> (\"<subject>\") is on main. Closing."
tea issues close <idx>
```

**Opening the PR is not the finish line — watch it to green *and* mergeable.** A local pass
doesn't guarantee CI passes: it runs against the freshly merged result and can hit integration
problems with what's landed on `main` since, environment differences, or checks `act`/local
commands don't cover. After pushing, check state rather than assuming
(`tea pulls <index> --fields state,ci,mergeable`) and stay with it until both the checks
resolve *and* the PR is mergeable, fixing anything red, before calling the work done.

Green and mergeable are independent signals — a fully green run can still be blocked by a
conflict with `main`, a newly-required review, or a branch-protection rule, so checking one and
assuming the other is how a PR reports "done" while it's actually stuck. Watch both together
for as long as either is unresolved, re-checking mergeable state after CI resolves rather than
only before, and treat a regression in either — a new conflict, a requested review, a check
going red again — as still in progress, not a blip to wave off. A conflict found this way is
not a finding to report: it is work to do, immediately — see
[Fix your own conflicts](#fix-your-own-conflicts--proactively-not-when-someone-points-at-them).

### Fix your own conflicts — proactively, not when someone points at them

**A conflict on a PR you opened is yours, and it is fixed the moment you see it.** Not raised,
not noted for later, not waited out: `main` moves under open branches constantly, and a branch
that sits conflicted is one more thing for a human to notice and chase.

**A merge conflict makes the run moot — don't wait it out.** A build that cannot merge no
matter how it finishes is not worth sitting through. Resolve first, push, let CI re-run on the
new head. If the running checks are expensive (billed CI minutes, a slow `act` run), cancel
them once the conflict is confirmed rather than letting them finish for nothing.

The loop, whenever you are watching a PR at all:

1. **Read conflicts on every poll, beside CI** — not once at the start. A branch that was clean
   when you armed the watcher conflicts the moment anything lands on `main`.
2. **On a conflict: `git fetch origin main`, `git merge origin/main`, resolve, push.** Merge,
   never rebase, and never `--force`: the branch has been pushed and CI has seen it. In PR mode
   this is automatic — it is the task's own PR. In ask-permission mode, resolve locally and ask
   once to push, rather than leaving it conflicted while you wait.
3. **Re-check after the push.** The API needs a moment to recompute, and a resolution that
   silently reverted something (see *Submodule pins go backwards silently*) is worse than the
   conflict was.

#### `mergeable: false` is not the same as "conflicted"

**A draft PR reports `mergeable: false` because it is a draft.** So does a conflicted one, and
so does one waiting on a required review — one field, three causes, and the usual mistake is to
explain the first `false` away with whichever cause is already on your mind. Ask the API which
it is instead of reasoning about it:

```bash
tea api '/repos/{owner}/{repo}/pulls/<index>' | jq '{draft, mergeable, conflicted_files}'
```

| Reads | Means |
|---|---|
| `draft: true`, `conflicted_files: null` | The `WIP:` flag, nothing more. Not conflicted. |
| `conflicted_files: [...]` | A real conflict, in exactly those files. Act now. |
| `draft: false`, `mergeable: false`, `conflicted_files: null` | Neither — a required review or a protection rule. Say which, don't merge-and-hope. |

**Watch the PR's live head, not a sha you captured when you armed the watcher.** A poll loop
holding `sha=$(git rev-parse HEAD)` keeps reading statuses for a commit you replaced when you
pushed the resolution — it reports `pending` forever, on a run that will never move again.
Re-read `.head.sha` from the PR every iteration.

#### The pin conflict a bot will hand you

**When a dependency bot is bumping submodule pins, both sides moving the same gitlink is the
conflict you get, not a file conflict.** Your branch bumps a pin. The bot's PR bumps the same
pin. Whichever lands first conflicts the other.

- **The descendant wins, and it is proven rather than assumed** — see *Submodule pins go
  backwards silently* for the `merge-base --is-ancestor` check and the three verdicts.
- **Check it forward against both sides**: the pin `main` now carries, *and* the pin your branch
  forked from. A resolution that is forward from one and backwards from the other is the silent
  revert that section exists to prevent.
- Git often resolves this for you by fast-forwarding the submodule. It saying so in the merge
  output is not the check — run the check.

**`tea pulls <index> --fields ci` is not fully authoritative — it can drop a job's row
entirely** (a PR read all-green while `CI / E2E (Playwright)` had already failed and simply
wasn't in the table). It also emits OSC-8 hyperlink escapes around each job's link text, and
that text itself contains a colon (`https://…`) — a naive `CI / Test.*?:\s*(.+)` regex matches
the URL's colon, not the job's actual status, and silently returns garbage instead of erroring.
Strip both ANSI and OSC-8 sequences first, or the equivalent:

```bash
sed 's/\x1b\[[0-9;]*m//g; s/\x1b\]8;id=[0-9]*;[^\x07]*\x07//g; s/\x1b\]8;;\x07//g'
```

Then take each job's status from **after the last colon** in its block, not the
first. Before calling a PR green off `--fields ci` alone, cross-check the commit statuses API,
which doesn't drop rows:

```bash
tea api "/repos/{owner}/{repo}/commits/<sha>/statuses" \
  | jq -r 'sort_by(.created_at) | reverse | group_by(.context) | map(.[0]) | .[] | "\(.status)\t\(.context)"'
```

(group by context and take the newest — a context accumulates one row per state transition, so
naive dedup on status+context leaves stale `pending` rows sitting next to the real outcome.)

**Re-running one red job doesn't need a new commit, or even the whole run.** Neither the API
nor `tea` can trigger a re-run at all on this Forgejo (`POST .../actions/runs/{id}/rerun` and
`.../rerun-failed-jobs` both 404, and `tea actions runs` has no rerun verb), but the run's own page
does, at two granularities. `Re-run all jobs` (top right) restarts the whole pipeline. Less
obviously, **every job in the left-hand list carries its own small circular-arrow icon** — click
it to re-run *only that job*, and every job downstream of it (e.g. `Ship` behind `E2E`)
re-evaluates once it finishes, without re-running everything that already passed. Both land on a
fresh `.../jobs/{n}/attempt/{k}` URL, which is how you confirm it actually fired. This needs a
page that is actually authenticated — Claude-in-Chrome, not the in-app Browser pane, which has no
session on a private Forgejo and silently renders "Page not found" instead of the run. That
authenticated-browser requirement is for *clicking the re-run button* only — it does not apply to
*reading* the log. Diagnose before re-running rather than reflexively retrying: read the failing
step's log first, with `tea` (see the cookbook entry below), so a genuine regression doesn't get
waved off as a flake. A `net/http: TLS handshake timeout` fetching an anonymous Docker Hub token,
or anything else that is plainly the runner's network rather than the diff, is exactly what
re-running one job is for.

**Reading a job's log needs no browser — `tea actions runs logs` does it, on `tea` ≥ 0.15.1.**
The raw REST endpoints still 404 on a token (`/actions/jobs/{id}/logs` and friends), which is
what led earlier revisions of this file to call log access browser-only. That claim is stale.
Confirmed working end-to-end on 2026-09-16:

```bash
# 1. Get the run's numeric id — the API's own "id" field, not the PR's "#79"-style prettyref
#    the web URL and `tea pulls` show (that is a different, smaller counter).
tea api "repos/{owner}/{repo}/actions/runs" \
  | jq '.workflow_runs[] | select(.prettyref=="#<pr-number>") | {id, status, html_url}'

# 2. List that run's jobs to get each job's numeric id. `tea actions runs view <run-id>` itself
#    errors on a multi-job run (a client-side JSON unmarshal bug) — go to the API instead.
tea api "repos/{owner}/{repo}/actions/runs/<run-id>/jobs" | jq '.[] | {id, name, status}'

# 3. Read the failing job's full log.
tea actions runs logs --job <job-id> <run-id>
```

`--job` takes that per-job numeric `id`, not the job's name (`--job e2e` errors: "invalid job
ID: e2e") and not the `task_id` field next to it in the same JSON object (a different id space
that 404s). Check `tea --version` before assuming this path is blocked — a `blocked` label or a
hand-back that only cites "needs a browser session for the log" is wrong on `tea` ≥ 0.15.1.

**The per-job button is genuinely a click, not a scriptable call.** Network-inspected it: the
icon fires `POST /{owner}/{repo}/actions/runs/{run}/jobs/{job}/rerun` — a *web* route (no
`/api/v1/` prefix), distinct from the API path above that 404s. Confirmed it's session-gated, not
token-gated: `tea api -X POST '/{owner}/{repo}/actions/runs/<run>/jobs/<job>/rerun'` 404s (`tea`
always prefixes `/api/v1/`), and feeding `tea api` the same URL as `https://…` to bypass that
prefix gets a bare `Not found.` from Forgejo's own web router instead of a 401 — consistent with a
route guarded by session cookie + CSRF token, not a bug a token could route around. There is no
scripted shortcut here. The browser click is the mechanism, not an implementation detail of one.
The icon itself also isn't hover-gated in this Forgejo version — it sits visibly right where the
job's duration is, not revealed only on hover.

**Watch CI with `Monitor`, not `ScheduleWakeup`.** Stream the wait in the same turn rather than
ending it and re-entering later via `/loop` — the session reading as "busy" while it waits is
the accepted cost of keeping the wait in one place, with one continuous log of what was
checked and when, rather than split across wakeups. Poll at a cadence that matches what you're
actually waiting for (a build that takes ~8 minutes doesn't need 60s checks), and stop the
monitor as soon as the run resolves.

**A background agent has no `Monitor` and is not woken by CI finishing — ending its turn "to
wait" is a real cost, not a no-op.** A subagent spawned in the background (`Agent` with
`run_in_background: true`) only runs again if something sends it a message. Nothing pages it
when a run resolves. One observed this session ended a turn with *"I'll pause here and wait for
the next monitor notification"* — there is no such notification coming, so the harness's own
"agent stopped with no live children" signal re-fired the very next check as another empty
turn, and that repeated three times before it was caught and stopped by hand, each cycle
re-loading the agent's full context (~150k tokens) to say nothing. A background agent that
needs to watch a PR to green must **poll inside its own turn** — a shell loop calling
`tea pulls <index> --fields state,ci` (or `sleep`-and-retry) until the run resolves — and then
actually stop, rather than ending the turn on an assumption that it will be resumed later. If
polling in-turn is genuinely too slow for the task, that is a reason to run the wait in the
*parent* session (which does have `Monitor`) instead of the background agent, not a reason to
leave the agent idling.

Expectations:

- **Title:** same style as a commit subject — short, imperative, capitalized.
- **Body:** what changed and why, plus how it was verified (tests run, manual checks). Call
  out anything a reviewer needs to know: migrations, new env vars, config changes, follow-ups
  deliberately left out of scope.
- **Image or video evidence, attached durably, on every PR that changes anything visual.**
  This is a hard constraint, not a nice-to-have — do not open (or un-draft) such a PR
  without it, and do not consider the underlying task done until it's there.
  - **What counts as "visual":** any change to a template, stylesheet, or
    Stimulus/Turbo/frontend behaviour — anything a user would see or interact with
    differently. Pure backend/API/test/doc-only changes are exempt.
  - **Screenshots** for static/layout changes — before/after for changes to existing UI,
    one shot per new page/state for new UI (empty state, filled state, error/flash
    banners).
  - **Video (a short screen recording or GIF)** for anything interaction-heavy — a
    multi-step flow, drag-and-drop, an animation, or any behaviour a single frame can't
    convey. A string of screenshots the reviewer has to sequence themselves is not a
    substitute once there's a *sequence* to show.
  - **"Durably" means attached to the PR itself, not just pasted in chat** — a reviewer
    (or anyone reading the PR after the fact, once the branch is long gone) must be able
    to see it without having been in the conversation that produced it. Two ways, in
    order of preference:
    1. **Commit the file to the repo** (e.g. `docs/user-guide/images/<topic>/` for a
       repo with a user guide, or an equivalent `docs/` location) and embed it in the PR
       body via a **commit-pinned** raw URL —
       `https://git.grey.ooo/<owner>/<repo>/raw/commit/<sha>/<path>` — not a branch-pinned
       one, which breaks the moment the branch is deleted post-merge. This outlives the
       PR as documentation and survives an issue-tracker migration, since the file lives
       in the repo rather than Forgejo's attachment storage.
    2. **Upload as a PR attachment** via the Forgejo API
       (`POST /repos/{owner}/{repo}/issues/{index}/assets` — `tea` has no attachment
       command. It needs an API token) when the media isn't worth keeping in the repo
       long-term. Still durable (it's part of the PR's permanent record on Forgejo), just
       not version-controlled.
  - **Before calling a visual task done, check this list:**
    - [ ] Local checks pass (see [Before you commit](#before-you-commit))
    - [ ] The change was actually driven in a browser/app, not just inferred from the diff
    - [ ] Screenshot (or video, if interaction-heavy) captured for every new state
    - [ ] Evidence attached to the PR **durably** (commit-pinned repo link or Forgejo
          attachment) — not only shown in chat
    - [ ] CI watched to green *and* mergeable (see below)
- **CI must pass.** `.github/workflows/ci.yml` builds the production image and runs the
  project's quality gate (see [Before you commit](#before-you-commit)) before it will push an
  image or deploy. A red PR won't merge.
- **`main` carries a branch protection rule that enforces this, not just the workflow's own
  gating.** Every repo on this working agreement gets a required-status-check rule on `main`
  naming its CI job(s), so Forgejo itself refuses the merge button on a red or still-running
  PR — this is "merge on green" as a hard constraint, not a convention reviewers have to
  remember. `tea` has no branch-protection command. Set it with the API, once per repo:

  ```bash
  tea api -X POST '/repos/{owner}/{repo}/branch_protections' -d '{
    "branch_name": "main",
    "enable_status_check": true,
    "status_check_contexts": ["<job-name-from-ci.yml>", "..."]
  }'
  ```

  `status_check_contexts` names the job key(s) in `.github/workflows/ci.yml` (`jobs.<key>`),
  not the workflow name — a single-job `lint:` workflow is `["lint"]`. Check what's already
  there before creating a second rule for the same branch:

  ```bash
  tea api '/repos/{owner}/{repo}/branch_protections'
  ```

  This is independent of [per-PR automerge](#pull-requests) below: the branch protection rule
  stops an unfinished PR from being mergeable at all. Automerge is an opt-in convenience that
  merges a PR the moment it becomes mergeable, once armed.
- **Merge style:** the convention here is squash — PRs are squash-merged and Forgejo appends
  the PR number to the resulting commit subject (e.g. `Add Traefik ingress planner ... (#20)`).
  Because history is squashed, the *PR title* becomes the permanent commit subject — make it
  good. **This is a per-repo Forgejo setting (`default_merge_style`), not a hard rule** — check
  a repo's actual setting before assuming squash. `Grey.ooo/Someones.Computer` overrides it to
  `merge` (a merge commit per PR, no squashing) because it reads better in that repo's git
  history viewer. There, the PR title only labels the merge commit and does not replace the
  branch's own commit history.
- **One compact PR per distinct task.** Aim for the smallest change that fully delivers a
  single task, so review stays small and revertable. Split unrelated changes into separate
  branches/PRs. Before you stage, check `git status` and leave anything that doesn't belong
  to the task at hand out of the commit (stash it, or move it to its own branch).
- **A multi-phase feature is still one task, and stays one PR.** Breaking a feature's own
  implementation phases (e.g. schema, then service, then UI) into separate PRs multiplies
  review overhead and leaves the feature broken on `main` between merges, for no benefit most
  of the time — intermediate *commits* are the right place to mark phase boundaries, not
  intermediate PRs. Split into more than one PR only when a concrete reason forces it: a phase
  needs independent review sign-off or timing, a phase must ship and deploy before the next is
  safe to start, or the combined diff has grown too large to review as one unit. "It's tidier
  this way" is not a reason.

## Work in progress — mark WIP until all-green and mergeable

**A branch is WIP until local checks, CI, and mergeability are all green.** Until then it is
not ready for review, and the PR must advertise that it is unfinished.

**In [PR mode](#working-agreement-mode), opening the draft, watching it to green, and
stripping `WIP:` once it's all-green and mergeable are all automatic** — the steps below still
happen, they just don't wait for a per-step ask. Ask-permission mode runs the same steps on
request.

- **Open unfinished work as a draft.** `tea pulls create --draft` prepends `WIP:` to the
  title, and Forgejo treats a `WIP:`-prefixed PR as a draft that cannot be merged.
  **Needs tea ≥ 0.14.2** — older builds fail with `flag provided but not defined: -draft`
  rather than ignoring it, so no PR is created at all. There, pass `--title "WIP: <subject>"`
  instead, which is byte-for-byte what the flag does.
- **Take the `WIP:` off before merge.** Because the PR title becomes the squash-merge subject
  on repos using that style (see [Merge style](#pull-requests)), a leftover `WIP:` prefix
  would leak into permanent history there. Once the branch is
  all-green and mergeable, strip it with `tea pulls edit <index> --ready` (also ≥ 0.14.2,
  retitle in full with `--title '<final title>'` on older builds, or use the PR page). That is
  what marks the draft ready.
- **All-green means local, CI, *and* mergeable, not just one or two of them.** A local run can
  be green while CI is red, CI can be green on code you never ran locally, and both can be
  green while the PR itself can't merge (conflict with `main`, a required review, a
  branch-protection rule). All three must hold on the same commit before the branch leaves WIP
  — and since `main` can move while you wait on CI, re-check mergeable state after CI resolves,
  not only before.
  - **Local:** the project's quality gate passes in full — every check the diff earns (see
    [Before you commit](#before-you-commit)).
  - **CI:** `.github/workflows/ci.yml` is green on the pushed commit. After pushing, check the
    run rather than assuming — `tea pulls <index> --fields state,ci` shows the PR's CI state
    (there is no built-in `--watch` — re-run it or watch the PR page). `/ci-local` reproduces
    the pipeline with `act` before you ever push.
  - **Mergeable:** the PR has no conflicts with `main`, no outstanding required reviews, and no
    branch-protection rule blocking it — `tea pulls <index> --fields state,mergeable` or the PR
    page. Check it alongside CI, not as an afterthought once CI is already green.

### Sending a ready PR back to draft — rework isn't a quick fix

**Marking a PR ready is not one-way.** When review, CI, or a second look turns up something
that needs genuine rework rather than a small patch, put the `WIP:` prefix back on rather than
leaving the PR sitting "ready" while it's actually not.

- **Rework, not a quick fix:** a reviewer requests a design or approach change, a bug surfaces
  that needs more than a one-line patch, a coverage gap needs new test scaffolding, or your own
  re-check finds something the original pass missed. Contrast a red check that's an obvious,
  small fix (a typo, a flaky test, a lint) — fix that and keep going, no need to re-draft over
  it.
- **How:** `tea pulls edit <index> --title 'WIP: <title>'` — the same mechanism as opening
  draft in the first place, since a Forgejo draft here *is* the `WIP:` prefix, not a distinct
  API field (see [tea --draft caveats](#work-in-progress--mark-wip-until-all-green-and-mergeable)).
  There is no separate "un-ready" call.
- **Why it matters:** a PR sitting "ready" while it actually needs another pass invites a
  reviewer to re-review work that isn't finished, and "all-green and mergeable" doesn't
  distinguish "waiting on CI" from "waiting on a rewrite" — the `WIP:` prefix does.
- **Strip it again once the rework is done and all-green/mergeable hold** — same criteria and
  same command as the first time the PR left draft.

### Pure-docs PRs skip the draft

**A pull request whose diff is documentation and nothing else opens ready, not draft.**

```bash
tea pulls create --base main --title '…' --description "$(cat <file>)"   # no --draft, no WIP:
```

Draft exists to advertise that something is still *unknown* — a check that hasn't run, or ran
red. A docs-only change has nothing unknown about it: the entire gate that applies is
`make lint-markdown`, you can run all of it locally before you push, and CI's docs-only path
runs that same lint and nothing else. There is no second opinion still coming, so there is
nothing for a `WIP:` prefix to warn a reader about — it would only mean "this is finished but
the title says otherwise".

- **Run the lint before you push**, not after. `make lint-markdown` (`bin/lint-markdown.sh`)
  is the local half of all-green, and for this kind of change it is the whole of it.
- **Still let CI run** — see [Skipping CI](#skipping-ci-on-docs-only-changes). Opening ready
  costs no extra pipeline: `docs_only` gates the expensive jobs off already, exactly as
  `draft` would have. Pairing this exemption with `[skip ci]` is the one combination that
  fails, because then there is no run to be green.
- **Classify the diff, don't eyeball it** — see [Skipping CI](#skipping-ci-on-docs-only-changes)
  for what counts and for the classifier this repo ships. A mixed diff takes the ordinary
  draft-first path however small the code half is: a one-line `Makefile` tweak alongside a
  page of prose is a code change.

## Claiming work in flight

**Before you start on an index, claim it. When you stop, release it.** Sessions run in
parallel here — several worktrees, several agents, the same tracker — and the failure mode is
two of them resolving the same conflict or triaging the same issue, then racing each other's
pushes.

**A claim is two things and needs both.** The label **`⏳in-progress`** is what a sweep can
filter on. The **claim comment** naming the host and session is what makes the claim
*checkable* rather than merely visible. The label says someone is on it — the comment says
who, so the next session can ask whether that someone still exists instead of waiting out a
clock. Create the label once per repo if it isn't there:

```bash
tea labels create --name "⏳in-progress" --color FBCA04 \
  --description "Someone is actively working this right now — do not start a second pass on it"
```

**The name must not contain a space.** `tea issues edit` matches labels by name and silently
drops any name containing one — it exits 0 and prints the issue body while applying nothing,
so a claim fails open and a release leaves a dead claim behind, and numeric label ids are not
accepted as a way round it. Emoji are fine. Only the space breaks it. A repo still carrying
the spaced name renames it in place, so the indexes already labelled keep it:

```bash
tea api -X PATCH '/repos/{owner}/{repo}/labels/<id>' -d '{"name":"⏳in-progress"}'
```

| Step | Command |
|---|---|
| Check before starting | `tea issues list --state open --fields index,title,labels`, then read the claim comment (below) on anything labelled |
| Claim — label | `tea issues edit <idx> -L "⏳in-progress"` |
| Claim — comment | `tea comments add <idx> "<the claim line>"` — see below |
| Release — comment | `tea comments delete <comment-id>` |
| Release — label | `tea issues edit <idx> --remove-labels "⏳in-progress"` |

### The claim line

One comment, one line, four fields, posted as the label goes on and deleted as it comes off:

```bash
tea comments add <idx> "⏳ claim host=$(hostname -s) session=${CLAUDE_CODE_SESSION_ID:-?} pid=${CLAUDE_PID:-?} since=$(date -u +%FT%TZ)"
```

```text
⏳ claim host=MatthewcBookNeo session=c1953e1f-84db-48cc-85c2-997b43e05f7d pid=75701 since=2026-08-18T10:21Z
```

- **Always all four fields**, in that order, on the first line of the comment — a reader parses
  them positionally. A field you genuinely can't fill is `?`, never omitted: an absent `pid=`
  and a `pid=?` are the same claim to a human and different strings to `grep`.
- **`host` is `hostname -s`, not the pretty name.** `scutil --get ComputerName` returns
  `Matthew’s MacBook Neo` — spaces and a curly apostrophe, in a field that gets split on
  whitespace.
- **`session` and `pid` come from the environment, not from a guess** —
  `$CLAUDE_CODE_SESSION_ID` and `$CLAUDE_PID` are exported into every session's shell. They are
  what make the claim checkable. A claim line carrying `session=?` is a claim nobody can verify,
  so it falls back to the 24h rule like a foreign host's.
- **A subagent is not a separate claimant.** An `Agent` dispatched from a session inherits its
  `$CLAUDE_CODE_SESSION_ID` and `$CLAUDE_PID`, so every claim a fan-out writes names the one
  session — which is right, because the workers die with it and one liveness check answers for
  all of them. Don't invent per-worker identifiers.
- **Read claims through the API, never `tea comments list`.** The listing truncates each body
  at ~80 characters with an ellipsis — in *every* output format including `-o json` — which
  lands mid-claim-line and silently eats `since=`, usually `pid=` too. The API returns bodies
  whole, and the id you need to delete on release:

  ```bash
  tea api '/repos/{owner}/{repo}/issues/<idx>/comments' \
    | jq -r '.[] | select(.body | startswith("⏳ claim")) | "\(.id)\t\(.body)"'
  ```

- **One live claim line per index.** Finding two means a session died without releasing —
  resolve it by the liveness check below, then delete the dead one rather than adding a third.

### Is the claiming session still alive?

A claim line naming **this** host is verifiable, and proof beats the clock: a session that is
demonstrably gone is not holding anything, whatever the timestamps say.

| The claim says | What you can check | Verdict |
|---|---|---|
| A host that isn't yours | Nothing — there is no cross-host signal | Unverifiable: fall back to the 24h rule below |
| This host, transcript written within the last 30 min | `stat` on the session transcript | **Live.** Skip the index and say so |
| This host, transcript stale **and** the pid gone or not a `claude` | `stat` + `ps` | **Dead.** Take it, and say what proved it |
| This host, `session=?` or `pid=?` | Not enough to identify it | Unverifiable: 24h rule |

```bash
find ~/.claude/projects -maxdepth 2 -name "<session>.jsonl" \
  -exec stat -f '%Sm %N' {} \;      # BSD/macOS; GNU: -exec stat -c '%y %n' {} \;
ps -p <pid> -o command=             # empty, or a command that isn't claude, = gone
```

- **The transcript is the liveness signal. The pid is the corroboration.** A live session
  appends to `~/.claude/projects/<slugified-cwd>/<session-id>.jsonl` on every message and tool
  result, so its mtime tracks activity to the second. A pid on its own does not: pids are
  reused after a reboot, and the desktop app runs several `claude` processes that are not the
  session. Both signals must agree before you take a claim — a stale transcript with the pid
  still alive is a session that is *stuck*, which is someone's problem to look at, not yours to
  overwrite.
- **The transcript path is found, not constructed.** The slug is the session's cwd, so a
  worktree session's transcript is not under the project's own directory — `find` for the
  session id rather than deriving a path from the repo you happen to be in.
- **A claim from a host that isn't yours is stale, and yours to take, only when both of these
  hold** — check, don't judge:

  ```bash
  tea api '/repos/{owner}/{repo}/issues/<idx>/timeline'   # label, comment, commit events
  ```

  1. The `label` event that applied `⏳in-progress` is **more than 24h old**, and
  2. **nothing on the index is newer than it** — no commit, push, or comment.

  Say you took it and which of the two you checked. Don't silently steal it. One rule, one
  wording — a skill that repeats it in its own words is the bug this section exists to prevent.
- **Taking a claim takes its open ledger row with it.** A session that died holding an index
  left time unlogged as well as a label — close its row and log the minutes before you start
  your own, see [Tracking time](#tracking-time).
- **Release on every exit path**, not just success. Blocked, handed back, skipped after a
  closer look: the comment goes, the label comes off, or the next session treats a dead claim
  as live work.
- **`-L` adds, `--remove-labels` removes, and there is no combined form** — claiming and
  releasing are separate commands, and `tea issues edit` prints the issue body rather than the
  label set, so its output is not confirmation. Re-read the index to check.
- **Never mark a claim in the title.** PR titles become the permanent squash-merge subject
  (see [Pull requests](#pull-requests)), so a marker left in one leaks into history exactly the
  way a stray `WIP:` does. The emoji lives *in the label name* and in a comment, both of which
  are just as visible in the UI and cannot end up in a commit message.

PRs take the same label and the same claim line through the same commands — PR and issue
indexes share one space.

## Tracking time

**Work done on an issue or PR is logged against it, and the figure comes from a ledger you
keep yourself.** Note the clock when you start on an index and when you stop, keep the rows in
memory, add the minutes up, and write the total once with `tea times add`. A git log says what
changed, not what it cost, and unlogged time is unrecoverable after the fact.

**Forgejo's stopwatch is not used here.** There is one stopwatch per user for the whole
instance, so with a dozen worktree sessions running at once, starting a timer anywhere
silently stopped and logged whichever timer was already running — dumping one session's
elapsed time, in full, onto an index it had walked away from. `tea api /user/stopwatches`
reports only your own timers, so nothing could see the collision coming and nothing could
detect it afterwards. A ledger you keep per session has no shared state to collide over.

### The ledger

`time-ledger.md`, in the memory directory named in your system prompt. That directory is keyed
to the project rather than the checkout, so every worktree session of the project appends to
one file — which is what lets a surviving session finish a dead one's row. Give it ordinary
memory frontmatter (`type: project`) and one pointer line in `MEMORY.md`. Unlike every other
memory file it is state rather than a fact, so it is appended to, never rewritten.

```markdown
| index | host | session | started | ended | minutes | logged |
|---|---|---|---|---|---|---|
| 862 | MatthewcBookNeo | c1953e1f | 2026-08-18T09:14Z | 2026-08-18T10:41Z | 87 | 862-87m |
| 862 | MatthewcBookNeo | c1953e1f | 2026-08-18T11:02Z |  |  |  |
```

- **`session` is the first block of `$CLAUDE_CODE_SESSION_ID`** — enough to match a claim line
  against a row, short enough to keep the table readable.
- **Open a row before the first read or edit of the index**, with `started` and nothing else.
  `date -u +%FT%TZ` is the timestamp. UTC throughout, so rows from different machines sort.
- **Close it when you stop working *that index*, and that includes going into a wait.** Time
  spent watching CI, or sitting on a question to the user, is not working time — close the row,
  open a fresh one when work resumes. Many short rows summed at release is the accurate answer.
  one row spanning a two-hour CI wait is not.
- **`logged` is empty until the minutes reach Forgejo**, then it carries the `tea times add`
  you ran (`862-87m`). It is the only guard against double-logging, and `tea times add` is
  additive — running it twice on the same rows quietly doubles the index's total.
- **An open row at the end of a session is a defect**, the same way a still-running stopwatch
  was. Closing the ledger is part of finishing, like a clean `git status`.

### Logging it

On release, sum every unlogged row for the index and write the total once:

| Task | Command |
|---|---|
| The clock, in UTC | `date -u +%FT%TZ` |
| Log the total (h/m/s, a bare `90m` or `45s` is fine) | `tea times add <idx> 1h25m` |
| Confirm it landed | `tea times list '#<idx>' --total` |
| Read your own, everywhere | `tea times list --mine --total` |

- **PRs share the issue index space** — `tea times add <pr-index>` is the same command.
- **Round to the minute and don't dress it up.** These are ledger figures, not measurements
  off a timer. A rounded number is fine, a suspiciously precise one is worse than useless.
- **A wrong figure is fixed by deleting the entry and re-adding it** — `tea times` cannot
  subtract.
- **A row you inherit is logged as the dead session's, not as yours.** When you take a claim
  from a session that died mid-work, its transcript mtime *is* the time it stopped: close the
  open row at that timestamp, log those minutes to the index, and only then open your own row.
  The work happened. The session that did it just isn't around to write it down.

### What gets timed, and what doesn't

**A row belongs to an index, so work that isn't about one index doesn't get one.** The test is
not "was this effort real" — it is "is there a single index this time is *owed* to".

| Kind of work | Timed |
|---|---|
| One issue or PR — reading it, verifying it, fixing it, deciding it's blocked | **Yes**, from before the first edit until you stop |
| A long pass over a single index (a triage narrowed to it, a scoping rewrite) | **Yes** — all of it is owed to that index |
| A sweep across many indexes — a mergeability scan, a tracker-wide triage, a backlog read | **No** |
| Work that names no index at all — `/vcs-check`, `/ci-local`, `/audit-docs` | **No.** They gate or audit the repo, not an index. `/audit-docs` reports findings. The issues someone files from them are timed when someone *works* them |

A skill that works one index at a time is covered by this section and states only *when* it
opens and closes a row — the ledger, the commands and the traps stay here, so a correction
lands once. A skill that is exempt names the row above that exempts it.

## Quick reference

| Task                                   | Command                                    |
|----------------------------------------|--------------------------------------------|
| New branch off main                    | `git switch -c fix/thing main`             |
| Rename a non-conforming branch         | `git branch -m fix/thing`                  |
| Title a session                        | `#<issue>`/`PR#<idx>` + branch — see [Session titles](#session-titles-mirror-the-branch) |
| Stage a file                           | `git add path/to/file`                     |
| Review staged diff                     | `git diff --staged`                        |
| Which mode is active?                  | Check the repo's `CLAUDE.md` — see [Working agreement mode](#working-agreement-mode) |
| Commit (permission per [mode](#working-agreement-mode)) | `git commit` |
| Push branch (permission per [mode](#working-agreement-mode)) | `git push -u origin fix/thing` |
| Open PR                                | `tea pulls create --base main`             |
| Open draft PR (not yet all-green)      | `tea pulls create --base main --draft` (tea ≥ 0.14.2, else `--title 'WIP: <title>'`) |
| Open a pure-docs PR (no draft)         | `tea pulls create --base main` — see [Pure-docs PRs](#pure-docs-prs-skip-the-draft) |
| Is this diff docs-only?                | `git diff --name-only main...HEAD \| ./scripts/docs-only-change.sh` (where the repo ships one) |
| Did a merge move a submodule pin?      | `git diff --name-only <base> HEAD -- <submodule path>` |
| Is that pin move forward or backwards? | `git -C <submodule> merge-base --is-ancestor <old> <new>` — exit 0 = forward |
| Mark draft ready (drop `WIP:`)         | `tea pulls edit <index> --ready` (tea ≥ 0.14.2, else `--title '<title>'`) |
| Send a ready PR back to draft for rework | `tea pulls edit <index> --title 'WIP: <title>'` — see [Sending a PR back to draft](#sending-a-ready-pr-back-to-draft--rework-isnt-a-quick-fix) |
| Show a PR's CI state                   | `tea pulls <index> --fields state,ci`      |
| Show a PR's CI + merge state           | `tea pulls <index> --fields state,ci,mergeable` |
| Why is it unmergeable — draft, conflict, or review? | `tea api '/repos/{owner}/{repo}/pulls/<index>' \| jq '{draft, mergeable, conflicted_files}'` |
| Fix your own conflict                  | `git fetch origin main && git merge origin/main`, resolve, push — see [Fix your own conflicts](#fix-your-own-conflicts--proactively-not-when-someone-points-at-them) |
| Reproduce CI locally                   | `/ci-local` (`act`)                        |
| Open a ledger row (note the clock)     | `date -u +%FT%TZ` — see [Tracking time](#tracking-time) |
| Log an index's summed minutes          | `tea times add <idx> 1h25m`                |
| Confirm the time landed                | `tea times list '#<idx>' --total`          |
| Claim an index (issue **or** PR)       | `tea issues edit <idx> -L "⏳in-progress"` + a claim comment |
| The claim line                         | `⏳ claim host=$(hostname -s) session=$CLAUDE_CODE_SESSION_ID pid=$CLAUDE_PID since=$(date -u +%FT%TZ)` |
| Read claims (full bodies + ids)        | `tea api '/repos/{owner}/{repo}/issues/<idx>/comments'` |
| Release it                             | `tea comments delete <id>` then `tea issues edit <idx> --remove-labels "⏳in-progress"` |
| Is the claiming session still alive?   | `find ~/.claude/projects -maxdepth 2 -name '<session>.jsonl'` + `ps -p <pid>` — see [Claiming work in flight](#is-the-claiming-session-still-alive) |
| Is a foreign host's claim stale?       | `tea api '/repos/{owner}/{repo}/issues/<idx>/timeline'` — see [Claiming work in flight](#claiming-work-in-flight) |
