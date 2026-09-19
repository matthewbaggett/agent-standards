# ASD-STE100 — Simplified Technical English for docs

ASD-STE100 is a controlled-language standard for technical writing. The Aerospace, Security
and Defence Industries Association of Europe (ASD) publishes it, free, at
[asd-ste100.org](https://www.asd-ste100.org/). Aircraft maintenance manuals use it. A reader
with limited English, or a non-native English speaker, must follow an instruction from it
without doubt.

Our docs carry instructions too — for a human, or for an agent that must act on the words
without guessing. Short, plain, unambiguous sentences serve that reader better than elegant
prose. `CLAUDE.md`, `docs/**`, and `README.md` follow ASD-STE100 for that reason.

**This file is a practical adaptation, not the full standard.** The current edition (Issue 9,
January 2025) has 53 writing rules and a dictionary of about 900 approved words. Check
[asd-ste100.org](https://www.asd-ste100.org/) for the authoritative rule text and the full
dictionary. When this file and the official standard disagree, the official standard wins —
update this file to match.

## The two parts

ASD-STE100 has two parts:

1. **Writing rules.** Grammar and style rules for two kinds of text: *procedural* (an
   instruction — do this) and *descriptive* (a fact — this is true).
2. **A dictionary.** About 900 general words. Each approved word has one meaning and one
   part of speech. "Close" is approved as a verb ("close the file"), not as an adjective
   ("the close deadline") — use "near" for that sense instead.

## Core writing rules

| Rule | What it means here |
|---|---|
| One instruction, or one fact, per sentence | Split a compound sentence into two plain ones. Don't join two instructions with "and" or "then". |
| Keep sentences short | About 20 words for an instruction, about 25 words for a fact. Split a long sentence. Don't add a clause to make it fit. |
| One topic per paragraph | About six sentences at most. Start a new paragraph for a new topic. |
| Active voice | Name who does the action. "Run the migration," not "The migration should be run." Use passive voice only when the actor is genuinely unknown or doesn't matter. |
| Imperative for instructions | Give a command a bare verb. "Open the file," not "You should open the file" or "The file needs to be opened." |
| Plain verb tenses only | Infinitive, imperative, simple present, simple past, simple future, and a past participle used only as an adjective. Avoid "has been running" or "would have run" — say what happened, in one simple tense. |
| "-ing" words as nouns only for a real technical thing | "The build tooling" names a thing and is fine. Don't use an "-ing" clause to replace a full sentence ("Deploying the change, the worker restarted" is two facts, not one). |
| No semicolons | Write two sentences instead. |
| Short noun clusters | Three words at most, stacked before a noun. "The build worker log" is fine. "The build worker log retention policy setting" isn't — restructure with "of" or "for": "the retention policy for the build worker log". |
| Keep every small word | Don't drop an article, or "that"/"which", to save space. "The file that changed" reads clearer than "The file changed" when you mean the modifier, not a claim that the file changed. |
| Lists over prose | A sequence of steps, or more than about three items, goes in a numbered or bulleted list — never as a run-on paragraph. |
| State a hazard up front | A warning or caution goes before the step it protects, and names the actual risk. Don't bury it in the middle of a sentence about something else. |

## Technical Names and Technical Verbs — our jargon still works

The general 900-word dictionary can't name a Symfony/Doctrine/Forgejo stack. ASD-STE100 allows
two exceptions, outside that dictionary:

- **Technical Names** — nouns for a specific real thing: a class, a tool, a command, a
  product. `PHPStan`, `Doctrine`, `Twig`, `tea`, `Forgejo`, `ManagedServiceProvisioner` are all
  Technical Names here.
- **Technical Verbs** — verbs for a specific technical action in our stack. "Migrate the
  database" and "hydrate the entity" both count.

Use the same name for the same thing, every time. Don't vary it for style — a reader (or an
agent) must not have to guess whether two different names mean two different things. Spell out
an abbreviation on first use in a doc, then use the short form for the rest of it.

A Technical Name doesn't excuse a hard sentence. Keep the sentence *around* the name simple,
even when the name itself is long.

## Words to avoid, and a plain replacement

This is a short list of common cases, not the full dictionary. Check
[asd-ste100.org](https://www.asd-ste100.org/) before you treat it as final.

| Avoid | Use instead | Why |
|---|---|---|
| however | but | Two words for the same job. Use the shorter one. |
| utilize | use | Same meaning, plainer word. |
| in order to | to | "In order to" adds three words that carry no extra meaning. |
| prior to | before | Plainer word, same meaning. |
| subsequent to | after | Plainer word, same meaning. |
| approximately | about | Plainer word, same meaning. |
| sufficient | enough | Plainer word, same meaning. |
| commence | start / begin | Plainer word, same meaning. |
| terminate | stop / end | Plainer word, same meaning. |
| ensure | make sure | Plainer phrase, same meaning. |
| obtain | get | Plainer word, same meaning. |
| purchase | buy | Plainer word, same meaning. |
| and/or | "and", or "or" — pick the one you mean | "And/or" hides two different instructions in one sentence. That breaks the "one instruction per sentence" rule. |
| since (to mean "because") | because | "Since" already carries a time meaning ("since Tuesday"). Reusing it for cause brings back the ambiguity the dictionary exists to remove. |

## Before and after

**Before:** "Whenever you're watching a PR for a check to resolve, watch its merge state
alongside it, since `main` can move underneath the branch while CI runs, turning a clean run
into a conflicted PR."

**After:** "Watch the PR's merge state at the same time as its checks. `main` can move while CI
runs. A clean CI run can still end in a conflicted PR."

**Before:** "With several worktree sessions running at once, picking the obvious time means two
branches choose the same name against the same base, and git raises an add/add conflict on the
filename after the work is done."

**After:** "Several worktree sessions can run at once. Two branches can pick the same obvious
time for a migration name. Git then reports an add/add conflict on that filename, after the
work is done."

## Scope

**Applies to:** prose in `CLAUDE.md`, `docs/**`, `README.md`, and the markdown in
`skills/*/SKILL.md` and `commands/*.md`, in every project that imports this standard.

**Also applies to comments and docblocks in source files** — `.php`, `.go`, `.js`, `.jsx`,
`.ts`, `.tsx` today (`lint-ste100.php`'s own `sourceExtensions()` names the exact list). Vale
extracts only the comment text for these, so the code itself stays out of scope — a semicolon
ending an ordinary statement is never flagged, only one written in prose inside a docblock. A
docblock explaining *why* is exactly the kind of writing this standard exists for, and it is
read by the same engineers `docs/**` is.

**Also applies to tracker prose a skill drafts on the project's behalf** — an issue body, a PR
body, a comment — even though that text never lands as a file in the repo. **This is the step
most often skipped, because nothing forces it the way a git-tracked file forces `--base` to see
it.** Treat it as mandatory, not optional, every time: write the body to a scratch file first
(the working agreement already requires this, for the unrelated reason that inline strings
break on apostrophes and backticks), check it with `bin/lint-ste100.php --file <path>`, fix
what it reports, and only then hand it to `tea`. A PR whose *code* is clean but whose *own
body* has never been run through this check is half the job — see
[VCS.md's Pull requests section](VCS.md#pull-requests) for where this step sits in the actual
create/edit sequence.

**Doesn't apply to:** the code itself (statements, identifiers), config values, file paths,
command output, commit messages and PR titles (their own rules live in
[VCS.md](VCS.md)), and a direct quote from an external source.

**New and edited prose follows these rules now.** A full rewrite of existing docs or existing
code comments isn't required today. Clean up old prose when you touch it anyway — a normal
edit, or an `/audit-docs` pass — rather than as one large pass.
