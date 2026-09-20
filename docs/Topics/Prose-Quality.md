# Prose quality: read like a quality human-written product

The goal is not "pass a linter." The goal is prose that reads like a careful person wrote it,
comfortable for the reader, not a checklist of rules applied to text. [ASD-STE100.md](ASD-STE100.md)
is the base layer. It fixes ambiguity and keeps sentences short and literal. This file layers
project-specific rules on top of it, each one aimed at the same target: writing that doesn't
feel generated.

**Applies to:** the same scope as ASD-STE100.md. That's `CLAUDE.md`, `docs/**`, `README.md`,
`skills/*/SKILL.md`, `commands/*.md`, and (opt-in, via `--code`) source-code comments. Tracker
prose (an issue body, a PR body, a comment) a skill drafts on the project's behalf is in scope
too, same as ASD-STE100.md's own "Scope" section.

## No em dash or en dash

Write the sentence a different way instead: two sentences, a comma, a colon, or parentheses,
whichever actually fits the thought. Pick based on what the two halves are doing to each other:

- Two independent statements, one setting up the other. Use two sentences.
- A shorter aside inside a longer sentence. Use parentheses or a comma.
- A list or an explanation that follows directly. Use a colon.

**Why:** the em dash is a heavy tell of generated text. It's overused in exactly the way this
file's own "read like a quality human-written product" goal argues against, reached for by
default instead of picked for a reason, the way a comma or a period usually is. Removing it
forces the same discipline ASD-STE100's semicolon rule already asks for. Pick the punctuation
that names the actual relationship between the two halves. Don't reach for the one connector
that can join anything to anything.

**Before:** `Watch the PR's merge state at the same time as its checks — main can move while CI
runs, and a clean run can still end in a conflicted PR.`

**After:** "Watch the PR's merge state at the same time as its checks. `main` can move while CI
runs. A clean run can still end in a conflicted PR."

**Before:** `The hook is fully generic — it needs only jq.`

**After:** "The hook is fully generic. It needs only `jq`."

This is enforced as `Microsoft.Dashes` and blocks the build like every other finding. See
[lint-prose-quality.php](../../tools/vale/lint-prose-quality.php)'s own docblock for the full
zero-tolerance policy. It isn't an ASD-STE100 rule. The official standard has no opinion on
dashes. It's this project's own addition, on top.

## Inclusive language

`lint-prose-quality.php` also runs [alex](https://github.com/get-alex/alex) for language that
reads as insensitive or inconsiderate: race, gender, ableism, orientation. Every finding it
reports blocks the build, same as every other check here. alex's general-purpose word list
flags plenty of ordinary technical usage (`host`, `kill`, `master`) that isn't insensitive in
context, so the rule IDs and the profanity source measured to be pure noise are dropped outright
before they ever reach that point, rather than reported and left to a human's judgement. See the
script's own docblock for the measured false-positive rate behind that list.

## Backlog

Existing prose written before a rule here existed isn't rewritten in bulk. Clean it up when you
touch the file anyway. That's the same policy ASD-STE100.md's "Scope" section already sets,
rather than one disruptive pass. The em-dash rule above is new. A dedicated cleanup pass for
pre-existing dashes across the tree is tracked separately from whichever change added this rule.
