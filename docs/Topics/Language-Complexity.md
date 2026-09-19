# Language Complexity

A linter stack that enforces the [Documentation style](../../CLAUDE.md#documentation-style--compact-and-information-dense)
and [Answering style](../../CLAUDE.md#answering-style--clear-concise-short) rules
mechanically, instead of relying on review to catch drift. It flags jargon, passive voice,
weasel words, run-on sentences, condescending phrasing, insensitive language, and readability
grade — for docs, PR/commit prose, and (best-effort) code comments.

## Stack

| Layer | Tool | Catches |
|---|---|---|
| Config | [`.vale.ini`](../../.vale.ini) | Wires the rules below into one `vale` run. |
| Rules | [Vale](https://vale.sh) + `write-good` package | Passive voice, weasel words (`usually`, `often`), wordy phrases (`it is`, `in order to`), sentences starting with `There is`. |
| Rules | `.vale/styles/GreyOOO/Jargon.yml` | Corporate/business jargon (`leverage`, `synergy`, `circle back`, ...) — swap suggestions to plain English. |
| Rules | `.vale/styles/GreyOOO/SentenceLength.yml` | Sentences running 32+ words — split them. |
| Rules | `.vale/styles/GreyOOO/Readability.yml` | Flesch-Kincaid grade level over 12 for the whole file. |
| Rules | Vale + `alex` package | Condescension (`obviously`), ableism, race/gender-coded terms — vale-side pass. |
| Rules | [alex](https://alexjs.com) (standalone) | The full insensitive/inconsiderate-language check — broader than the vale-ported subset. |
| Config | [`.alexrc`](../../.alexrc) | Allow-list for domain terms alex misreads as insensitive in tech prose (`host`, `just`, `failure`, ...). |
| Runner | [`scripts/lint-prose.sh`](../../scripts/lint-prose.sh) | Runs both tools via `docker run` (see [Tooling.md](Tooling.md)) — no local installs. |
| CI | [`.github/workflows/reusable-lint-language.yml`](../../.github/workflows/reusable-lint-language.yml) | A `workflow_call` job a consuming project's own workflow can call by reference, instead of copying the YAML. |

`vale sync` fetches the `write-good`/`alex`/base `Vale` packages into `.vale/styles/` at lint
time — `.gitignore` excludes those (generated, not ours); only `.vale/styles/GreyOOO/` is
tracked.

## Thresholds and why they're set where they are

- **Sentence length: 32 words.** Long enough that a genuinely complex technical sentence
  survives; short enough to catch run-ons that bury the point.
- **Readability grade: 12 (Flesch-Kincaid).** Started at 10, raised after linting this repo's
  own docs — precise technical prose (`opcache.validate_timestamps`, `property-hook TypeErrors`)
  scores high on FK because the metric counts syllables and identifier length, not actual
  complexity. Grade 12 still fails writing that's needlessly convoluted, without forcing
  precise vocabulary out of technical docs. A false positive on a specific line — a table row
  of command names, for example — is often better fixed by wrapping the term in backticks
  (Vale skips code spans) than by chasing the number down.
- **Jargon, weasel words, wordiness: always errors (fail CI).** These have close-to-zero
  false-positive cost — `leverage` almost never needs to stay `leverage`.
- **Passive voice: warning (visible, doesn't fail CI).** A genuinely useful signal, but one
  that flags legitimate passive constructions often enough (`CI is red`, `the PR is merged`)
  that blocking on it would create noise agents route around instead of fixing.

## Running it

```bash
scripts/lint-prose.sh                          # the default doc set (see below)
scripts/lint-prose.sh docs README.md some/file.md
printf '%s' "$pr_body" | scripts/lint-prose.sh --stdin
```

With no arguments, it lints `docs CLAUDE.md README.md commands languages frameworks` — the
markdown surface of this repo. A consuming project should point it at its own doc set instead
(see [Wiring into a consuming project](#wiring-into-a-consuming-project)).

Exit code is nonzero if either tool reports an `error`-level Vale alert or any `alex` finding
— both fail CI. Vale `warning`/`suggestion`-level alerts print but don't fail the build.

## Scope: what gets linted where

| Surface | Mechanism |
|---|---|
| Markdown docs (`docs/**`, `CLAUDE.md`, `README.md`, `commands/**`) | `scripts/lint-prose.sh` — the primary target. |
| PR/commit descriptions | `scripts/lint-prose.sh --stdin`, fed the title + body. This repo's own `.github/workflows/lint-language.yml` does this on `pull_request`; `/vcs-check` (in a consuming project) can do the same for the commit message before it's written. |
| Code comments | Best-effort, not wired into CI by default. False-positive rates on short inline comments run high, and most languages' comment syntax needs project-specific extraction. Run `scripts/lint-prose.sh --stdin` on an extracted comment block by hand when a comment reads like it needs it — a multi-sentence docblock, a long inline explanation. |

## Wiring into a consuming project

1. Copy or symlink `.vale.ini`, `.vale/styles/GreyOOO/`, `.alexrc`, and `scripts/lint-prose.sh`
   into the project. Or `@`-import this file, and point `lint-prose.sh`'s default target
   list — the `targets` array — at the project's own doc paths.
2. Add a "Language" row to the project's own "Quality gate" table in its root `CLAUDE.md`, so
   `/vcs-check` picks it up (see [Requirements on the consuming project](../../README.md#requirements-on-the-consuming-project)).
3. Call the reusable workflow from the project's own `.github/workflows/*.yml`, pointing
   `targets` at its own doc paths:

   ```yaml
   jobs:
     lint-language:
       uses: git.grey.ooo/Grey.ooo/agent-standards/.github/workflows/reusable-lint-language.yml@main
       with:
         targets: "docs README.md CLAUDE.md"
   ```

   This calls the shared job definition without copying it — but the linter files from step 1
   still need to live in the project's own checkout, since the reusable job just runs
   `./scripts/lint-prose.sh` at the caller's repo root.

## Tuning

- **A term is legitimate jargon here, not corporate-speak** (a real technical term, a proper
  noun): wrap it in backticks so Vale treats it as code, or remove it from
  `.vale/styles/GreyOOO/Jargon.yml`'s `swap` map if it's wrong for every project, not just this
  line.
- **alex misreads a domain word as insensitive** (this repo already allow-lists `host`,
  `just`, `failure`, and similar): add the rule ID — not the word — to `.alexrc`'s `allow`
  list. Find the rule ID in alex's own output (the second-to-last column, e.g. `host-hostess`),
  since `allow` matches against that, not the literal text.
- **A whole style is too noisy to be worth it** (this repo already turned off `Vale.Spelling`
  and `write-good.E-Prime`): set `<Style>.<Rule> = NO` in `.vale.ini`.
