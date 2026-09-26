# Version Control

How we use git in this repo: what's expected when committing, branching, and opening a pull
request. These are the working rules — some are hard constraints, noted inline.

**Forgejo at `git.grey.ooo` is canonical — code, issues, PRs, and CI all live there.** GitHub
is a read-only mirror kept for visibility only; never treat it as a source of truth, and never
push to it, comment on it, or open issues/PRs against it.

## Ground rules (hard constraints)

- **Never commit without explicit permission.** Do not run `git commit` (or `git push`)
  until the author of the change has explicitly asked for it. Staging and writing a commit
  message on request is fine; committing on your own initiative is not.
- **No AI attribution in commit messages.** Do not add `Co-Authored-By: Claude`,
  "Generated with Claude Code", or any similar trailer or line. Commit messages describe the
  change, nothing else.
- **Use `tea`, never `gh` — for everything, not just PRs.** Forgejo is the source of truth
  for code, issues, PRs, *and* CI run state. The `gh` CLI talks to the GitHub mirror, which
  can silently show stale or absent data (mirrored CI doesn't run there); it must not be
  used, not even read-only. If a task seems to need `gh`, that's a sign to reach for `tea`
  instead, not a reason to make an exception.
- **Don't commit secrets.** `.env` carries dev defaults; real secrets belong in `.env.local`
  or the deploy host's `prod.env`, never in a tracked file.

## Before you commit

There is no phpstan or php-cs-fixer in this project. The quality gate is the test suite at
100% coverage plus the lints CI runs — all must pass:

```bash
composer test:coverage                              # ParaTest + 100% coverage gate
composer validate --strict --no-check-publish       # composer.json is well-formed
php bin/console lint:yaml config --parse-tags        # YAML config parses
php bin/console lint:twig templates                  # Twig templates parse
```

`composer test:coverage` runs the suite under coverage and fails if it drops below 100%
(`bin/coverage-gate.php`). `composer test` is the faster no-coverage run for the inner loop.
`/vcs-check` runs the whole gate at once and reports each result.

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

## Commit messages

Match the existing history (`git log --oneline`): a short, imperative, capitalized subject
line describing the change. If there is a related PR or issue, mention it.

```
Add Traefik ingress planner (HTTP detection + hostname/label projection)
Require an organization before creating an application
Run local docker stack on port 7500
```

- Imperative mood ("Add", "Fix", "Remove"), not past tense.
- Keep the subject roughly ≤ 72 chars; no trailing period.
- Add a body (blank line, then prose or bullets) when the *why* isn't obvious from the
  subject. Explain intent and consequences, not a line-by-line diff.
- No AI-attribution trailers (see ground rules above).
- **Write multi-line bodies to a file and pass them by reference** — `git commit -F <file>`,
  `tea pulls create --description "$(cat <file>)"`. Inline heredocs and quoted `--description`
  strings break on apostrophes, backticks, and nested `$(...)`; a file sidesteps all of it.

### Skipping CI on docs-only commits

CI (`.github/workflows/ci.yml`) triggers on `push` and `pull_request`, so it fires even for
changes it can't meaningfully test — a commit that only touches `docs/`, `README.md`, or
other non-code files. For those, tag the commit with **`[skip ci]`** (or `[ci skip]`) and the
run won't queue.

- **Docs-only means docs-only.** Use it only when the commit changes nothing CI would
  exercise (build, tests/coverage, YAML/Twig lints). If a commit mixes docs with any code,
  config, or CI change, let CI run.
- **It's checked on the pushed head commit** — put the tag on the tip of the push, not an
  earlier commit.
- **It stays in history.** PRs are merged with a merge commit, so branch commits — and
  their `[skip ci]` tags — are preserved (see [Pull requests](#pull-requests)). Harmless on
  a docs-only commit; another reason not to put it on anything else.
- **A skipped run is not a green run.** If branch protection requires the CI checks, skipping
  leaves them pending rather than passing; only skip where that won't block the merge.

## Branching

Work on a branch, never commit straight to `main`.

**The branch name is an invariant, not a creation-time choice.** Whatever branch you are on
must be named `<type>/<short-description>` — check this before starting work, not just when
creating a branch. Tooling (worktrees, IDE integrations) may drop you onto an auto-created
branch with a non-conforming name like `claude/<slug>`; that name does not get a pass for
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

## Pull requests

PRs merge into `main` and are the review gate. Use `tea` (Forgejo):

```bash
git push -u origin <branch>              # only with permission (see ground rules)
tea pulls create --base main             # add --title / --description, or it will prompt
```

**Opening the PR is not the finish line — watch it to green.** A local pass doesn't guarantee
CI passes: it runs against the freshly merged result and can hit integration problems with
what's landed on `main` since, environment differences, or checks `act`/local commands don't
cover. After pushing, check state rather than assuming (`tea pulls <index> --fields state,ci`)
and stay with it until the checks resolve, fixing anything red, before calling the work done.

**A merge conflict makes the run moot — don't wait it out.** If `tea pulls <index>
--fields state,ci` (or the PR page) shows a merge conflict against `main` while a build is
still running, that build cannot merge no matter how it finishes. Rebase/resolve first, then
re-push — the conflict blocks the merge regardless of CI's outcome, so there is no reason to
sit through it. If the running checks are expensive (e.g. billed CI minutes, a slow `act`
run), cancel them once the conflict is confirmed rather than letting them finish for nothing.

Expectations:

- **Title:** same style as a commit subject — short, imperative, capitalized.
- **Body:** what changed and why, plus how it was verified (tests run, manual checks). Call
  out anything a reviewer needs to know: migrations, new env vars, config changes, follow-ups
  deliberately left out of scope.
- **Screenshots on every PR that changes anything visual.** If the change touches a template,
  stylesheet, or Stimulus behaviour, the PR body must include screenshots of the result —
  before/after for changes to existing UI, each new page/state for new UI (empty state, filled
  state, error/flash banners). A reviewer should see the feature without checking out the
  branch. Two ways to get them rendering inline, in order of preference:
  1. **Commit them to the user guide** (`docs/user-guide/images/<topic>/`, referenced from a
     `docs/user-guide/<topic>.md` page) and embed them in the PR body via raw-branch URLs
     (`https://git.grey.ooo/<owner>/<repo>/raw/branch/<branch>/docs/user-guide/images/…`).
     The screenshots then outlive the PR as end-user documentation.
  2. **Upload them as PR attachments** via the Forgejo API
     (`POST /repos/{owner}/{repo}/issues/{index}/assets` — `tea` has no attachment command;
     needs an API token) when the images aren't worth keeping in the repo.
- **CI must pass.** `.github/workflows/ci.yml` builds the production image, validates
  `composer.json`, lints YAML and Twig, and runs `composer test:coverage` (100% gate) before
  it will push an image or deploy. A red PR won't merge.
- **Merge style:** PRs are merged with a merge commit (Forgejo `default_merge_style: merge`),
  subject `Merge pull request '<PR title>' (#20) from <branch> into main`. Branch commits are
  kept, so both the *PR title* and every *commit message* on the branch are permanent history
  — make them all good.
- **One compact PR per distinct task.** Aim for the smallest change that fully delivers a
  single task, so review stays small and revertable. Split unrelated changes into separate
  branches/PRs. Before you stage, check `git status` and leave anything that doesn't belong
  to the task at hand out of the commit (stash it, or move it to its own branch).

## Work in progress — mark WIP until all-green

**A branch is WIP until both local checks and CI are all-green.** Until then it is not ready
for review, and the PR must advertise that it is unfinished.

- **Open unfinished work as a draft.** `tea pulls create --draft` prepends `WIP:` to the
  title, and Forgejo treats a `WIP:`-prefixed PR as a draft that cannot be merged.
- **Take the `WIP:` off before merge.** Because the PR title is embedded in the merge-commit
  subject, a leftover `WIP:` prefix would leak into permanent history. Once the branch is
  all-green, edit the title to drop it (`tea pulls edit <index> --title '<final title>'` or
  the PR page) — that is what marks the draft ready.
- **All-green means both sides pass, not just one.** A local run can be green while CI is red,
  and CI can be green on code you never ran locally. Both must be green on the same commit
  before the branch leaves WIP.
  - **Local:** `composer test:coverage` passes and the YAML/Twig/`composer validate` lints are
    clean (see [Before you commit](#before-you-commit)).
  - **CI:** `.github/workflows/ci.yml` is green on the pushed commit. After pushing, check the
    run rather than assuming — `tea pulls <index> --fields state,ci` shows the PR's CI state
    (there is no built-in `--watch`; re-run it or watch the PR page). `/ci-local` reproduces
    the pipeline with `act` before you ever push.

## Quick reference

| Task                                   | Command                                    |
|----------------------------------------|--------------------------------------------|
| New branch off main                    | `git switch -c fix/thing main`             |
| Rename a non-conforming branch         | `git branch -m fix/thing`                  |
| Stage a file                           | `git add path/to/file`                     |
| Review staged diff                     | `git diff --staged`                        |
| Commit (**with permission only**)      | `git commit`                               |
| Push branch (**with permission only**) | `git push -u origin fix/thing`             |
| Open PR                                | `tea pulls create --base main`             |
| Open draft PR (not yet all-green)      | `tea pulls create --base main --draft`     |
| Mark draft ready (drop `WIP:`)         | `tea pulls edit <index> --title '<title>'` |
| Show a PR's CI state                   | `tea pulls <index> --fields state,ci`      |
| Reproduce CI locally                   | `/ci-local` (`act`)                        |
