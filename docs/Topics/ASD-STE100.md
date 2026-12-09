# Simplified technical English for docs

ASD-STE100 is a controlled-language standard for technical writing. The Aerospace, Security
and Defence Industries Association of Europe (ASD) publishes it, free, at
[asd-ste100.org](https://www.asd-ste100.org/). Aircraft maintenance manuals use it. A reader
with limited English, or a non-native English speaker, must follow an instruction from it
without doubt.

This project's docs carry instructions too. A human reads them, or an agent that must act on
the words without guessing. Short, plain, unambiguous sentences serve that reader better than
elegant prose. Every Markdown file follows ASD-STE100 for that reason.

[Prose-Primer.md](Prose-Primer.md) is the short form of this file, and of
[Prose-Quality.md](Prose-Quality.md). Read the primer before you write. Read this file when you
need the rule behind a finding.

[Prose-Quality.md](Prose-Quality.md) layers project-specific rules on top of this file. Both
aim at the same goal, from a different angle: prose that reads like a quality human-written
product, not generated text.

**This file is a practical adaptation, not the full standard.** The current edition (Issue 9,
January 2025) has 53 writing rules and a dictionary of about 900 approved words. Check
[asd-ste100.org](https://www.asd-ste100.org/) for the authoritative rule text and the full
dictionary. When this file and the official standard disagree, the official standard wins.
Update this file to match.

## The two parts

ASD-STE100 has two parts:

1. **Writing rules.** Grammar and style rules for two kinds of text: *procedural* text gives an
   instruction ("do this"), and *descriptive* text states a fact ("this is true").
2. **A dictionary.** About 900 general words. Each approved word has one meaning and one part
   of speech. ASD-STE100 approves "close" as a verb ("close the file"), not as an adjective
   ("the close deadline"). Use "near" for that sense instead.

## Core writing rules

| Rule | What it means here |
|---|---|
| One instruction, or one fact, per sentence | Split a compound sentence into two plain ones. Do not join two instructions with "and" or "then." |
| Keep sentences short | About 20 words for an instruction, about 25 words for a fact. Split a long sentence. Do not add a clause to make it fit. |
| One topic per paragraph | About six sentences at most. Start a new paragraph for a new topic. |
| Active voice | Name who does the action, for example "run the migration" rather than a passive equivalent. Use passive voice only when the actor is genuinely unknown or does not matter. |
| Imperative for instructions | Give a command a bare verb, for example "open the file" rather than an indirect phrasing like "you should open the file." |
| Plain verb tenses only | Infinitive, imperative, simple present, simple past, simple future, and a past participle used only as an adjective. Avoid stacked tenses like "has been running" or "would have run": say what happened, in one simple tense. |
| "-ing" words as nouns only for a real technical thing | "The build tooling" names a thing and is fine. Do not use an "-ing" clause to replace a full sentence ("Deploying the change, the worker restarted" is two facts, not one). |
| No semicolons | Write two sentences instead. |
| No contractions | Write each word out in full: `do not`, `it is`, `can not`. A possessive such as `the user's file` stays legal. The commit check reads each whole staged file. So a file with a contraction converts when someone edits it. The file `.github/prose-baseline.txt` lists the old contractions, so CI passes. Write it again with `--write-baseline` after you convert a file. |
| Short noun clusters | Three words at most, stacked before a noun. "The build worker log" is fine, but "the build worker log retention policy setting" is not. Restructure with "of" or "for," as in "the retention policy for the build worker log." |
| Keep every small word | Do not drop an article, or a word like "that" or "which," to save space. "The file that changed" reads clearer than "The file changed" when you mean the modifier, not a claim that the file changed. |
| Lists over prose | Put a sequence of steps, or more than about three items, into a list. Use numbers or bullets, not a paragraph. |
| State a hazard up front | A warning or caution goes before the step it protects, and names the actual risk. Do not bury it in the middle of a sentence about something else. |

## Technical names and technical verbs: Jargon still works

The general 900-word dictionary can not name a Symfony/Doctrine/Forgejo stack. ASD-STE100 makes
two exceptions, outside that dictionary:

- **Technical Names**: nouns for a specific real thing, such as a class, a tool, a command, or
  a product. `PHPStan`, `Doctrine`, `Twig`, `tea`, `fj`, `Forgejo`, `ManagedServiceProvisioner` are
  all Technical Names here.
- **Technical Verbs**: verbs for a specific technical action in this project's stack. "Migrate
  the database" and "hydrate the entity" both count.

Use the same name for the same thing, every time. Do not vary it for style. A reader, or an
agent, must not have to guess whether two different names mean two different things. Spell out
an abbreviation on first use in a doc, then use the short form for the rest of it.

A Technical Name does not excuse a hard sentence. Keep the sentence *around* the name simple,
even when the name itself is long.

## Words to avoid, and a plain replacement

This is a short list of common cases, not the full dictionary. Check
[asd-ste100.org](https://www.asd-ste100.org/) before you treat it as final.

| Avoid | Use instead | Why |
|---|---|---|
| `however` | `but` | Two words for the same job. Use the shorter one. |
| `utilize` | `use` | Same meaning, plainer word. |
| `in order to` | `to` | "`In order to`" adds three words that carry no extra meaning. |
| `prior to` | `before` | Plainer word, same meaning. |
| `subsequent to` | `after` | Plainer word, same meaning. |
| `approximately` | `about` | Plainer word, same meaning. |
| `sufficient` | `enough` | Plainer word, same meaning. |
| `commence` | `start` / `begin` | Plainer word, same meaning. |
| `terminate` | `stop` / `end` | Plainer word, same meaning. |
| `ensure` | `make sure` | Plainer phrase, same meaning. |
| `obtain` | `get` | Plainer word, same meaning. |
| `purchase` | `buy` | Plainer word, same meaning. |
| `and/or` | "and," or "or": pick the one you mean | Hides two different instructions in one sentence. That breaks the "one instruction per sentence" rule. |
| `since` (to mean "because") | `because` | "Since" already carries a time meaning ("since Tuesday"). Reusing it for cause brings back the ambiguity the dictionary exists to remove. |

## Before and after

**Before:** `Whenever you're watching a PR for a check to resolve, watch its merge state
alongside it, since main can move underneath the branch while CI runs, turning a clean run into
a conflicted PR.`

**After:** "Watch the PR's merge state at the same time as its checks. `main` can move while CI
runs. A clean CI run can still end in a conflicted PR."

**Before:** `With several worktree sessions running at once, picking the obvious time means two
branches choose the same name for the same base, and git raises an add/add conflict on the
filename once the work finishes.`

**After:** "Several worktree sessions can run at once. Two branches can pick the same obvious
name for a migration at the same time. Git then reports an add/add conflict on that filename,
once the work finishes."

## Scope

**Applies to:** prose in every Markdown file (`**/*.md`), in every project that imports this
standard. That covers `CLAUDE.md`, `README.md`, `docs/**`, skills, and commands. It also
covers the `languages/` and `frameworks/` layers and each nested `CLAUDE.md`. It also
applies to tracker prose a skill drafts on the project's behalf: an issue body, a PR body, or a
comment. This is true even though that text never lands as a file in the repo. Write it to a
scratch file first. The working agreement already requires this, for the unrelated reason that
inline strings break on apostrophes and backticks. Then check it with
`bin/lint-prose-quality.php --file <path>` before you send it. The Forgejo scripts of `tools/forgejo/` run the same lint on each title,
body, and comment, and send nothing when it finds a problem. Pass the file to the script with
`--body-file`. See [Forgejo-Scripts.md](Forgejo-Scripts.md#text-you-send) and the lint
script's own `--file` usage note.

**Does not apply to:** code itself, config values, file paths, command output, commit messages
and PR titles (their own rules live in [VCS.md](VCS.md)), and a direct quote from an external
source. A source-code *comment* is prose a person wrote, not code. It is in scope, but only where
a project opts in with `bin/lint-prose-quality.php --code` (or `.github/workflows/lint-prose.yml`'s
`full` mode). See that script's own docblock for why this is opt-in, instead of folded into the
default scope described earlier.

**Every file in scope must pass today. New prose and old prose both.** This repo's own CI
(`.github/workflows/ci.yml`) runs `bin/lint-prose-quality.php --all --code` on every PR and
every push to `main`. It checks the whole tree, not only the lines a change adds. There is no
backlog exception left: a file's prose can not ride along uncorrected once this repo tracks it.
