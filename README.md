# Grey.ooo agent-standards

Shared Claude Code working agreement for Grey.ooo projects: answering style, git/VCS ground
rules, and the slash commands that enforce them — plus optional, layered language- and
framework-specific conventions. Extracted from `someones.computer`, Printshop, and Interchange
so every repo stays coherent instead of drifting copy-by-copy.

## Layering

Three layers, each independently importable — a project only pulls in what applies to it:

| Layer | Path | Applies to |
|---|---|---|
| Universal | `CLAUDE.md`, `docs/Topics/*.md`, `commands/*.md`, `skills/*/SKILL.md`, `tools/vale/` | Every project, any language |
| Language | `languages/<lang>/CLAUDE.md` (+ topic docs) | Every project in that language |
| Framework | `frameworks/<name>/CLAUDE.md` (+ topic docs) | Every project on that framework |

Only `languages/php/` and `frameworks/symfony/` exist today, since that's what's been audited
so far. Add a new layer the same way: a `CLAUDE.md` entry point, only facts confirmed across
**two or more repos** (a single project's quirk belongs in that project's own `docs/Topics/`,
not here — see [Documentation-Conventions.md](docs/Topics/Documentation-Conventions.md)).

## What's in here

| Path | Purpose |
|---|---|
| `CLAUDE.md` | Portable "Answering style" / "Documentation style" sections, a Forgejo-not-GitHub callout, a tooling callout, the two "show it" rules (a task list for progress, a rendered picture for state), and the "seeing changes through" habits (watch CI to green, run the app). `@`-import into a project's root `CLAUDE.md`. |
| `docs/Topics/VCS.md` | Full git/VCS working agreement (branching, commits, PRs, CI, WIP rules). `@`-import from a project's own `docs/Topics/VCS.md` reference, or point straight at this copy. |
| `docs/Topics/ASD-STE100.md` | ASD-STE100 Simplified Technical English rules for `CLAUDE.md`/`docs/**` prose — writing rules, a word-substitution table, worked examples. Required by the root `CLAUDE.md`'s "Documentation style" section, not optional like the two rows below. |
| `docs/Topics/Prose-Quality.md` | Project-specific rules layered on top of ASD-STE100, aimed at prose that reads like a quality human-written product rather than generated text (the em/en dash ban is the first one). Same required scope as `ASD-STE100.md`. |
| `docs/Topics/Documentation-Conventions.md` | The `docs/Topics/` + `Errata.md` + `Plans/` + `Issues/` documentation structure. **Optional** — only adopt if the project actually organises docs this way. |
| `docs/Topics/Claude-in-CI.md` | Principles for running Claude headlessly and unattended inside a CI pipeline (kill switches, credential scoping, evidence verification, fail-closed trust gates, harness testing). **Optional**, only relevant if the project is building or running that kind of automation. Interactive Claude Code use needs none of it. |
| `docs/Topics/Tooling.md` | Prefer `docker run` for one-off tooling over local installs. Never extend a project's own `docker-compose.yml` just to get a tool. `@`-import from a project's own `docs/Topics/Tooling.md` reference, or point straight at this copy. |
| `commands/audit-docs.md` | `/audit-docs` — checks docs against the codebase for drift. Fully generic. |
| `commands/vcs-check.md` | `/vcs-check` — checks branch naming, then runs whatever quality gate the *consuming project's own* `CLAUDE.md` documents. Generic by design — see [Requirements on the consuming project](#requirements-on-the-consuming-project). |
| `commands/ci-local.md` | `/ci-local` — reproduces the project's CI/CD pipeline locally via `act` (Forgejo Actions semantics, not GitHub's). Generic by design, same requirement. |
| `commands/file-an-issue.md` | `/file-an-issue` — thin pointer to the `file-an-issue` skill, needed only because this project's client resolves typed `/name` invocations against `commands/`, not `skills/`. |
| `tools/vale/` | Enforces the writing standard from [docs/Topics/ASD-STE100.md](docs/Topics/ASD-STE100.md) with [Vale](https://vale.sh): `lint-prose-quality.php` and `lint-prose.sh` (both symlink into the project's `bin/`) and `vale.ini` (symlink into the project root as `.vale.ini`). See [Vale-based ASD-STE100 linting](#vale-based-asd-ste100-linting-optional). `lint-prose-quality.php` checks tracked files (`--code` widens it to source-code comments). `lint-prose.sh` checks text that has no file yet, such as a draft issue body, a PR body, or a comment. A project symlinks all three and keeps its own copy of none of them. `styles/ASD-STE100/` holds the project's own words-to-avoid and no-semicolons rules. `styles/{Microsoft,Readability}/` vendor two unmodified, permissively licensed community packages, wired in as extra coverage. Every finding from them blocks the build, same as `Microsoft.Dashes` (which bans the em dash and the en dash). Read `lint-prose-quality.php`'s own docblock and [Prose-Quality.md](docs/Topics/Prose-Quality.md) for why. Nothing under `styles/` needs copying or symlinking, because `vale.ini` points straight into this submodule. |
| `.github/workflows/lint-prose.yml` | Reusable (`workflow_call`) wrapper around `bin/lint-prose-quality.php`: `mode: diff` (PR-scoped) or `mode: full` (whole tree, `--all --code`). A consuming project calls it instead of copying its steps. See [Vale-based ASD-STE100 linting](#vale-based-asd-ste100-linting-optional). |
| `.github/workflows/lint-prose-full.yml` | Calls `lint-prose.yml` in `mode: full`, on push to `main` (plus `workflow_dispatch`) only — its own dedicated trigger, not a `pull_request`-gated job in `ci.yml`, so it never runs on a PR and nothing needs an `if:` to skip it. |
| `.github/workflows/lint-tracker-prose.yml` | Runs `bin/lint-prose.sh` against a PR body or comment *after* it's posted (`pull_request_target`, `issue_comment`). Flags a blocking result with a reply comment. A reference implementation to copy, not a reusable workflow — needs its own `on:` triggers per repo, and a token secret with comment permission to post the flag comment. This repo uses the org-level `GREYOOO_WRITE_PAT`. A project without an equivalent org secret needs its own repo-level one — see the workflow's own header comment. |
| `scripts/*.sh` | Small, single-purpose checks this repo's own CI runs against itself — see [This repo's own CI](#this-repos-own-ci-dogfooding) below. Each script is generic enough to copy into a consuming project's own pipeline, not agent-standards-specific. |
| `.github/workflows/ci.yml`, `.github/actionlint.yaml` | This repo's own `act`-reproducible CI, described below. A reference pipeline to copy and adapt, not something a consuming project imports directly the way it imports `CLAUDE.md` or `commands/`. |
| `hooks/stop-recap.sh` | `Stop` hook: enforces the "Answering style" section by blocking the first attempt to end a turn with an instruction to give a clean, concise recap. Fully generic. Needs only `jq`. |
| `hooks/check-wiring.sh` | `SessionStart` hook: checks that this submodule is populated and that the project's symlinks into it resolve, because an empty submodule breaks both silently. **Copy it into the project, do not symlink it** (see [Session-start wiring check](#session-start-wiring-check-recommended)). Fully generic. No dependencies. |
| `hooks/check-workroot-branch.sh` | `SessionStart` hook: warns when the main checkout (not a worktree) has drifted off its default branch, because every `git worktree add` in the project forks from whatever that checkout currently has checked out. Symlink it (see [Session-start workroot-branch check](#session-start-workroot-branch-check-recommended)). Fully generic. No dependencies. |
| `tools/worktree-fleet/` | `WorktreeCreate`/`WorktreeRemove`/`SessionStart`/`SessionEnd` hooks that create, tear down, and reap a per-task worktree's own dev stack and port claim. See [Worktree-Fleet.md](docs/Topics/Worktree-Fleet.md). A reference implementation extracted from a PHP/Symfony + Docker Compose project, not a drop-in: copy it, then work through its own "Before you adapt this" checklist. |
| `git-hooks/` | Suggested, **opt-in**, advisory-only real git hooks — `pre-commit` (conflict markers, a branch-discipline reminder, a large-file nudge), `pre-push` (the prose lint scoped to the exact range being pushed, a branch-naming reminder), and `pre-pr` (interactively prompts for a PR title and body, lints both with `bin/lint-prose.sh`, and asks before proceeding). None of them are wired in automatically — a person runs `git-hooks/install.sh` once, which sets `core.hooksPath` for `pre-commit`/`pre-push` after checking nothing else already owns it. `pre-pr` is not a git hook (there is no such git event) and is run by hand or from a skill. See [VCS.md's "Suggested git hooks (opt-in)"](docs/Topics/VCS.md#suggested-git-hooks-opt-in). |
| `skills/*/SKILL.md` | Seven skills, five Forgejo-tracker skills extracted from `someones.computer` plus `self-check` and `weekly-qc` — see [Skills](#skills) below for what each does and what it needs. `port-to-sw-agents` is the one exception: it stays here, see [Maintaining this repo](#maintaining-this-repo). |
| `languages/php/CLAUDE.md` | PHP-specific gotchas plus the ParaTest/100%-coverage quality-gate convention. Also the shared `matthewbaggett/php*` base image's prod-tuned opcache footgun, confirmed independently in all three source repos. |
| `languages/php/bin/coverage-gate.php` | Vendored coverage gate: reads a PHPUnit/ParaTest Clover XML report and fails below a threshold (100% by default). Symlink it into a consuming project's `bin/`, same pattern as the slash commands. |
| `frameworks/symfony/CLAUDE.md` | Symfony/API Platform-specific gotchas — the `lint:yaml`/`lint:twig` quality-gate additions (Twig only where the project renders it), and the `routes.yaml` prefix vs. `uriTemplate` behaviour. |

### Skills

Unlike `commands/`, these are not all-or-nothing — each one assumes something about how a
project runs beyond the universal git+Forgejo+`tea` baseline, and adopting one that doesn't fit
just produces a skill that stalls or asks for things the project doesn't have. Check the
"Needs" column before symlinking:

| Skill | Does | Needs |
|---|---|---|
| `resolve-pr-conflicts` | Sweeps open PRs for merge conflicts and stale-red CI against `main`, merges and pushes the fix back | Nothing beyond the universal baseline, plus the project's own quality-gate command to prove a resolution (Phase 6 reads it from the same place `/vcs-check` does) |
| `ask-me-questions` | Harvests open decisions from the tracker and code, puts them to the user as `AskUserQuestion` popups, writes the answers back | Nothing beyond the universal baseline |
| `issue-triage` | Verifies the whole tracker against the code, orders it into waves, groups related issues, unsticks conflicted PRs, starts the top group as a PR | An actively-used Forgejo tracker (milestones, labels) worth verifying against — a project with a handful of untriaged issues gets less out of this than one running a real backlog. Runs `resolve-pr-conflicts` internally, so needs the same quality-gate hookup. |
| `triage-loop` | Runs `issue-triage`'s read/verify/order/group, then works the backlog as a **ward**: counts the beds (worktree stacks) the machine can hold open, and admits that many *isolated* patients (issue groups that touch no common file). Attended by default — one work chip per patient, each clicked session handing back when it finishes. `auto` instead admits to background workers that heartbeat a five-word status onto the task list | Everything `issue-triage` needs, plus a workflow that can actually run several worktrees in parallel (a stack-per-worktree setup, or equivalent) — on a machine with one bed, this collapses to `issue-triage` with extra measurement overhead. `auto` additionally means nobody approves the commits each worker makes, so a project that wants a human gate uses the default |
| `file-an-issue` | Takes a freetext issue report, asks only what would otherwise leave it `needs-scoping`, confirms the draft with the user, lints every string it will persist, files it in Forgejo, then wakes this project's running `triage-loop` worker or starts one in a fresh work chip | Nothing beyond the universal baseline for filing itself. Phase 4's lint needs `bin/lint-prose.sh`, the symlink to this repo's canonical `tools/vale/lint-prose.sh`. Without that symlink, Phase 4 is a no-op. Phase 6 is a no-op on a project that hasn't adopted `triage-loop` |
| `all-good` | Checks the *current* checkout for anything uncommitted — edits, untracked files, gitignored-but-present secrets, stray stashes — and reports each as salvage-into-a-PR, safe-to-discard, or back-this-up-before-it's-lost. Exits with a plain "All good" or a short table. Read-only, no side effects | Nothing beyond the universal baseline |
| `self-check` | Checks that a consuming project's own wiring works — the submodule, every symlink, the `CLAUDE.md` imports and quality-gate table, the Vale-based lint if adopted. Complements `hooks/check-wiring.sh`'s automatic per-session check with the parts that need judgement | Nothing beyond the universal baseline |
| `weekly-qc` | Runs a QC pass on a fixed schedule that a per-push check misses — full suite on `main`, `/audit-docs`, a live-build check, a dependency scan, a flaky-test scan — and files each regression as a new Forgejo issue. Fixes nothing itself | A schedule (a Forgejo Actions cron trigger, or equivalent), plus the project's own quality-gate command |

Each skill states its own project-specific seams inline (frontmatter `allowed-tools` that need
extending with the project's build/test commands, illustrative script and Makefile-target names
to swap for whatever the project actually ships) rather than assuming a stack. Read the skill
before symlinking it, not just this table.

Three more skills exist purely as **internal helpers** the ones above call — `babysit-ci`
(watches one PR to green-and-mergeable), `ward-cleanup` (reaps stale `.claude/worktrees`
checkouts before `triage-loop` counts beds), and `ward-status` (prints `triage-loop`'s own board,
read-only). Each is also fine to invoke standalone. They're just not something a project adopts
on its own the way the skills in the table above are.

#### How the skills call each other

```mermaid
flowchart LR
    Loop["/loop 30m\n(generic scheduler skill)"] -.->|reruns on a timer| TL

    TL["triage-loop"] -->|"Phases 1–5, unchanged"| IT["issue-triage"]
    TL -->|"before every bed count"| WC[["ward-cleanup"]]
    TL -->|"prints the ward board"| WS[["ward-status"]]
    TL -->|"watch an admitted bed\nto green-and-mergeable"| BC[["babysit-ci"]]
    TL -->|"unstick a patient's\nconflicted PR"| RP["resolve-pr-conflicts"]
    TL -->|"clear the needs-scoping\nbacklog before giving up"| AQ["ask-me-questions"]
    TL -->|"a worker's ready-to-archive check"| AG["all-good"]

    IT -->|"Phase 6: unstick every\nconflicted PR, worst-first"| RP
    BC -->|"a fresh conflict appears\nwhile watching"| RP
    IT -->|"Phase 6: before staging,\nin the worktree it lands a group in"| AG
    RP -->|"Phase 8: before removing\nthe scratch worktree"| AG
    WC -->|"on a flagged (dirty) worktree,\nthe salvage/discard call"| AG

    IT -.->|"writes '## What is\n*not* established'"| AQ
```

Solid arrows are an actual invocation (one skill's own steps say "run `/other-skill`"). Dashed
arrows are a weaker relationship — `/loop` re-firing `triage-loop` on a timer, and `issue-triage`
leaving open questions in an issue body that `ask-me-questions` later picks up, not a call.
Double-bordered boxes are the three internal helpers above. The rest are the five in the table.
`ask-me-questions` and `all-good` are always leaves — nothing they do invokes another skill in
this set.

### Maintaining this repo

`skills/port-to-sw-agents` is not for a consuming project — it doesn't symlink out. It's this
repo's own tool for keeping [sw-agents](https://github.com/manuevo-tech/sw-agents), the
Shapeways sibling of this repo, in sync: diff both repos, port what's missing on each side into
the other's own tooling and voice, open a PR. Run it here, not from a consuming project.

### This repo's own CI (dogfooding)

`.github/workflows/ci.yml` checks this repo against the same standards it asks consuming
projects to adopt. It has no app code to test, so every job checks docs, skills, hooks, and
the pipeline itself:

| Job | Checks | Backing script/tool |
|---|---|---|
| ASD-STE100 (Vale) | New or changed prose follows `docs/Topics/ASD-STE100.md`, diff-scoped | `.github/workflows/ci.yml` calls `lint-prose.yml` (`mode: diff`) → `bin/lint-prose-quality.php --base origin/main` |
| ASD-STE100 (whole tree + code comments) | Every in-scope doc, plus every source-code comment `.vale.ini` covers. Push to `main` only, never gates a PR | `.github/workflows/lint-prose-full.yml` calls `lint-prose.yml` (`mode: full`) → `bin/lint-prose-quality.php --all --code` |
| Markdown structure | Broken tables, missing fenced-code languages, bad link fragments | `markdownlint-cli2` (config: `.markdownlint-cli2.jsonc`) |
| ShellCheck | `hooks/*.sh`, `scripts/*.sh` and `tools/**/*.sh` are clean shell | `ludeeus/action-shellcheck` |
| actionlint | The workflow file itself parses, per VCS.md's "lint the workflows" rule | `actionlint` (suppressions, if any: `.github/actionlint.yaml`) |
| Skill/command frontmatter | Every `SKILL.md`/`commands/*.md` frontmatter block that exists is well-formed | `scripts/check-frontmatter.sh` |
| Doc link targets resolve | Relative links in `CLAUDE.md`, `README.md`, `docs/**` point at real files | `scripts/check-doc-paths.sh` |
| No AI-attribution trailers | No commit in the range carries `Co-Authored-By: Claude` or similar | `scripts/check-commit-attribution.sh` |
| Submodule pins move forward | Any touched gitlink is a descendant of its old commit | `scripts/check-submodule-pin-direction.sh` — a no-op here (agent-standards has no submodules), kept as the reference implementation |
| Secret scan | No credential-shaped string in the scanned history | `gitleaks` |

**`tools/vale/lint-prose.sh` has two ways in, not one.** A person or a skill runs it by hand
before posting a PR/issue body or a comment, same as always. `.github/workflows/lint-tracker-prose.yml`
runs it a second time, after the fact, on the PR/comment Forgejo already has — the net for text
that skipped the by-hand check. ShellCheck covers the script file itself. The ASD-STE100 job
above covers the rules both callers apply.

`scripts/docs-only-change.sh` classifies a diff as docs-only or not, per VCS.md's own rule.
This repo's CI does not gate on it today, since none of the jobs above are expensive enough
to need skipping — a consuming project with a real build/test suite wires its own expensive
jobs behind this classifier's output, the way `ci.yml`'s own `changes` job pattern
[VCS.md](docs/Topics/VCS.md#skipping-ci-on-docs-only-changes) describes.

Treat this pipeline as the reference implementation, not an import. A consuming project
copies the jobs that fit its stack and drops the rest. `vale-ste100` and `actionlint` apply
to any project that adopted those pieces. `markdownlint`, the frontmatter check, and the
doc-paths check apply to any project with `skills/`, `commands/`, or `docs/Topics/`.
`submodule-pin-direction` only earns its keep once a project actually consumes
`agent-standards` (or any other submodule) and can go backwards.

### Requirements on the consuming project

`vcs-check` and `ci-local` don't hardcode tool invocations — projects differ (host `composer`
vs. `docker compose exec <service> ...`, PHPUnit-only vs. PHPUnit+PHPStan+php-cs-fixer). Instead
they read the consuming project's own root `CLAUDE.md` for a "Quality gate" table (or
equivalent — a link to `docs/Topics/Testing.md`/`CI.md`) that names the concrete checks and how
to run them. Keep that table accurate locally. These commands are only as good as it is.
`resolve-pr-conflicts` and `issue-triage` read the same table to prove a merge or a started
group — one table, several consumers.

## Consuming this in a project

Add as a submodule, conventionally at `.claude/agent-standards`:

```bash
git submodule add https://git.grey.ooo/Grey.ooo/agent-standards.git .claude/agent-standards
```

> **Every clone and every worktree must initialise the submodule.** Run
> `git submodule update --init --recursive`. If you do not, `.claude/agent-standards/` is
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

**VCS doc:** point the project's VCS import straight at the shared copy instead of keeping a
local `docs/Topics/VCS.md`:

```markdown
@.claude/agent-standards/docs/Topics/VCS.md
```

**Tooling doc:** same pattern — `CLAUDE.md`'s tooling callout links to `docs/Topics/Tooling.md`
by relative path, so a consuming project needs that path to resolve too:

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
`.claude/settings.json` (there's no auto-discovery for hooks the way there is for commands and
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

### Vale-based ASD-STE100 linting (optional)

Symlink both wrapper scripts and the config — the actual rules never need copying, since
the shared `vale.ini` points `StylesPath` straight into this submodule:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/tools/vale/lint-prose-quality.php bin/lint-prose-quality.php
ln -s ../.claude/agent-standards/tools/vale/lint-prose.sh bin/lint-prose.sh
ln -s .claude/agent-standards/tools/vale/vale.ini .vale.ini
```

**Symlink all three. Don't copy any of them.** The rules and the scripts that apply them are
the same in every project, by design. A copied script drifts, and then two projects report
different results on the same text.

Needs [Vale](https://vale.sh) on `PATH` (a single static binary — pin it the same way the
project already pins any other one, for example via `mise`), PHP, and `jq`.

**Use the reusable workflow for CI instead of hand-copying steps.** `.github/workflows/lint-prose.yml`
wraps `php bin/lint-prose-quality.php` (installing Vale and PHP itself) behind two modes — `diff`
(PR-scoped, the default) and `full` (whole tree, `--all --code`, for a push-to-main or
scheduled audit job, not a PR gate — see that file's own comment for why). Call it instead of
reproducing its steps:

```yaml
jobs:
  lint-prose:
    uses: Grey.ooo/agent-standards/.github/workflows/lint-prose.yml@main
    with:
      mode: diff
```

Read `lint-prose-quality.php`'s own docblock before relying on it. It explains the diff-scoping
and the `--code` opt-in for source-code comments. It also explains the zero-tolerance policy:
every finding from the project's own style and the two vendored ones blocks. And it explains
why two entries from the standard's own word table aren't checked.

`bin/lint-prose.sh` covers the other half: text that no file holds yet. It takes stdin, a file
path, or an inline string, and it applies the same rules with the same zero-tolerance policy. A
person or a skill calls it by hand before posting a draft issue body, a PR body, or a comment.
The `file-an-issue` skill's Phase 4 is the worked example.
`.github/workflows/lint-tracker-prose.yml` is the second, after-the-fact check: it re-runs the
same script against a PR body or comment Forgejo already has, on `pull_request_target` and
`issue_comment`, and flags a blocking result with a reply comment. Copy that workflow (it is
not a `workflow_call` — a webhook-triggered workflow needs its own `on:` block per repo) and
point it at a token secret with comment permission — this repo already has one at the org
level (`GREYOOO_WRITE_PAT`). A project without an equivalent needs its own repo-level secret
instead. Without a working token it still lints in its own job log. It just can't post the
flag comment — see that file's own comment for where to create one.

| Job | Script | Input |
|---|---|---|
| Tracked prose, diff-scoped or whole-tree | `bin/lint-prose-quality.php` | `docs/**/*.md`, `CLAUDE.md`, `README.md`, `skills/*/SKILL.md`, `commands/*.md` |
| One scratch file a skill just wrote | `bin/lint-prose-quality.php --file <path>` | A path on disk |
| Text with no file at all | `bin/lint-prose.sh` | stdin, a path, or an inline string |

### Session-start wiring check (recommended)

`hooks/check-wiring.sh` tests two things: the submodule has content, and every symlink in
`.claude/commands`, `.claude/hooks` and `.claude/skills` resolves. It prints nothing when the
wiring is good. It prints a warning and the fix when the wiring is broken. It always exits 0.

**Copy this one. Do not symlink it.** Every other file here is symlinked, but this script
reports on the submodule being absent. A script inside the submodule does not exist in that
state, so it can never run. Each project keeps its own copy:

```bash
cp .claude/agent-standards/hooks/check-wiring.sh .claude/check-wiring.sh
chmod +x .claude/check-wiring.sh
```

Register it as a `SessionStart` hook. A `SessionStart` hook writes its stdout into the session
as context, so the warning reaches Claude at the point it matters:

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

The script is a copy, so it can go stale. When you change
`agent-standards/hooks/check-wiring.sh`, copy it to each consuming project again.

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
      - uses: actions/checkout@v4
        with:
          submodules: true
      - run: .claude/agent-standards/hooks/check-wiring.sh --ci
```

### Session-start workroot-branch check (recommended)

`hooks/check-workroot-branch.sh` warns when the main checkout — the one every `git worktree
add` in the project branches off of — has been left on something other than its default
branch. It only fires once the project actually has a linked worktree open (a lone checkout
mid-feature-work on its own branch is not the "workroot" role this guards), and it only
*warns*: it never switches branches for you, since there may be a reason it's parked there.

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

**Skills (optional, pick per project):** symlink the *directory*, not just `SKILL.md` — Claude
Code discovers a skill by its containing folder. Only symlink the ones whose "Needs" column
(above) actually matches this project. Symlinking one that doesn't fit costs nothing to try but
won't do anything useful:

```bash
cd .claude/skills
ln -s ../agent-standards/skills/resolve-pr-conflicts resolve-pr-conflicts
ln -s ../agent-standards/skills/issue-triage issue-triage
```

## Updating

Pull changes into a consuming project like any submodule bump:

```bash
git -C .claude/agent-standards pull origin main
git add .claude/agent-standards
git commit -m "Bump agent-standards"
```

## Scope

The universal layer assumes only: git + Forgejo (`git.grey.ooo`, canonical) with `tea`,
`act`-reproducible CI defined under `.github/workflows/`, and Docker available on the host for
one-off tooling (see `docs/Topics/Tooling.md`). That's true for any Grey.ooo repo regardless of
language. Anything more specific — Composer, `php bin/console`, PHPUnit/coverage gates,
AssetMapper/Twig — belongs in the `languages/`/`frameworks/` layers above, imported only where
it applies.
