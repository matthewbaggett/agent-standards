# Prose quality: Read like a quality human-written product

This project's goal isn't "pass a linter." The goal is prose that reads like a careful person
wrote it. It should feel comfortable to the reader, not like a checklist of rules applied to
text. [ASD-STE100.md](ASD-STE100.md) is the base layer. It fixes ambiguity. It keeps sentences
short and literal. This file adds project rules on top of it. Each rule aims at the same
target: writing that doesn't feel generated.

[Prose-Primer.md](Prose-Primer.md) condenses this file and ASD-STE100.md into one page of
habits. Read the primer before you write. Read this file for the reason behind a rule.

**Applies to:** the same scope as ASD-STE100.md: `CLAUDE.md`, `docs/**`, `README.md`,
`skills/*/SKILL.md`, `commands/*.md`, and (opt-in, via `--code`) source-code comments. Tracker
prose is in scope too. This means an issue body, a PR body, or a comment that a skill drafts on
the project's behalf. See ASD-STE100.md's own "Scope" section for the same rule.

**The dash rule reaches a code comment. The rest of the `Microsoft` style doesn't.**
`vale.ini` gives a source-code comment `ASD-STE100` plus `Microsoft.Dashes`, and nothing else.
That split is deliberate, and the reason is the shape of each rule. Most of `Microsoft` and all
of `Readability` measure prose: sentence length, passive voice, a whole-file reading score. A
three-line comment trips those constantly for no gain. `Microsoft.Dashes` measures nothing. It's
a plain token match, so a short comment can't trip it by accident.

A code comment is prose a person reads, so the dash rule holds there too. Issue #102 has the
measurement that settled it: this repo's own linter docblock had collected 54 spaced dashes
while the rule couldn't see them.

The inclusive-language check below is a third case. alex reads a whole file rather than
extracted comments, so it would read code as prose. It stays on Markdown only.

## No em dash or en dash

Write the sentence a different way instead: two sentences, a comma, a colon, or parentheses,
whichever actually fits the thought. Pick based on what the two halves are doing to each other:

- Two independent statements, one setting up the other. Use two sentences.
- A shorter aside inside a longer sentence. Use parentheses or a comma.
- A list or an explanation that follows directly. Use a colon.

**Why:** the em dash is a heavy tell of generated text. Writers overuse it. They reach for it by
default, instead of picking punctuation for a reason. This file's own goal, prose that reads
like a quality human-written product, rules out that habit. Removing the em dash forces
the same discipline that ASD-STE100's semicolon rule already asks for. Pick the punctuation
that names the actual relationship between the two halves. Don't reach for the one connector
that can join anything to anything.

**Before:** `Watch the PR's merge state at the same time as its checks — main can move while CI
runs, and a clean run can still end in a conflicted PR.`

**After:** "Watch the PR's merge state at the same time as its checks. `main` can move while CI
runs. A clean run can still end in a conflicted PR."

**Before:** `The hook is fully generic — it needs only jq.`

**After:** "The hook is fully generic. It needs only `jq`."

`Microsoft.Dashes` enforces this rule and blocks the build like every other finding. See
[lint-prose-quality.php](../../tools/vale/lint-prose-quality.php)'s own docblock for the full
zero-tolerance policy. It isn't an ASD-STE100 rule. The official standard has no opinion on
dashes. It's this project's own addition, on top.

## Inclusive language

`lint-prose-quality.php` also runs [alex](https://github.com/get-alex/alex) for language that
reads as insensitive or inconsiderate: race, gender, ableism, orientation. Every finding it
reports blocks the build, same as every other check here. alex's general-purpose word list
flags plenty of ordinary technical usage (`host`, `kill`, `master`) that isn't insensitive in
context. The rule IDs and the profanity source measured to be pure noise never reach that point:
this script drops them outright instead of reporting them for a human to judge. See the
script's own docblock for the measured false-positive rate behind that list.

## No backlog exception

Old prose used to get a pass. A new rule didn't apply until someone touched the file for some
other reason. Not anymore. CI runs `bin/lint-prose-quality.php --all --code` on every PR and
every push to `main`. Every tracked file must pass every rule, every time. See ASD-STE100.md's
"Scope" section for the full policy.
