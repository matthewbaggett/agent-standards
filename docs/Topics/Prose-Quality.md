# Prose quality: Read like a quality human-written product

This project's goal is not "pass a linter." The goal is prose that reads like a careful person
wrote it. It should feel comfortable to the reader, not like a checklist of rules applied to
text. [ASD-STE100.md](ASD-STE100.md) is the base layer. It fixes ambiguity. It keeps sentences
short and literal. This file adds project rules on top of it. Each rule aims at the same
target: writing that does not feel generated.

[Prose-Primer.md](Prose-Primer.md) condenses this file and ASD-STE100.md into one page of
habits. Read the primer before you write. Read this file for the reason behind a rule.

**Applies to:** the same scope as ASD-STE100.md: every Markdown file, and (opt-in, via
`--code`) source-code comments. Tracker
prose is in scope too. This means an issue body, a PR body, or a comment that a skill drafts on
the project's behalf. See ASD-STE100.md's own "Scope" section for the same rule.

**A code comment gets the same styles a Markdown file gets, less six rules.** `vale.ini` applies
all three styles to both. A comment is prose a person reads, so it earns the same standard.

An earlier version of this page said the opposite. It argued that `Microsoft` and `Readability`
measure document prose, and would trip constantly on a three-line comment. Measurement did not
support that. Vale computes neither `Readability` nor `Microsoft.SentenceLength` over
comment-extracted text at all, so the two rules that worry about length never fire on a comment.
A probe with a 60-word sentence in a docblock produced no length finding and no reading score.
What does fire is the per-sentence half: passive voice, filler words, and the word list. The
`ASD-STE100.NoContractions` rule also fires. Each reads as well in a comment as in a paragraph.

**Six rules stay off, because each one reads code as prose and gets it wrong.** `vale.ini` lists
them with the reason. A rule-by-rule count over 296 source files chose the list, not taste:
`Acronyms` and `Uppercase` flag quoted SQL such as `NOT NULL` and `CREATE TABLE`. `Ellipses`
flags the `...` that marks elided code. `UIVerbs` rewrites `click`, the precise word for a mouse
event. `GeneralURL` rewrites `URL`, usually an identifier. `Quotes` moves punctuation inside a
quoted literal, which changes what the literal says.

**The scan skips code, addresses, and `@see` targets in a code comment.** Vale reads a code
comment as plain text, with no Markdown parsing. So `lint-prose-quality.php` drops each finding
in a source file whose match touches one of these:

| Skipped | Example |
|---|---|
| Text inside a pair of backticks, also over two comment lines | `` `git log -1 --format=%cI` `` |
| Each line inside a fenced block in the comment | A command example in a docblock |
| A web address and an email address | `https://git.grey.ooo`, `someone@example.com` |
| The target of `@see` and `@link`, with or without braces | `{@see Controller::me()}` |

Vale's own `TokenIgnores` and `BlockIgnores` settings have no effect on a code comment, so the
script does the filtering. Vale still reads the whole file, so the filter can only remove a
finding. Put a name, a command, or an identifier in backticks. Then the scan does not read it as
prose.

**An exact quote stays in the baseline.** The scan does not skip text in double quotes. A quote
is prose, and a skip would also hide the faults in the prose that a person wrote around it. So
a quote that gives a finding stays as a row in the project's `--baseline` file. Do not reword the
quote to clear the finding. Then the quote is not exact. Do not change the line at all. A change
gives the line a new hash, so the old row goes stale and a new row appears.

The inclusive-language check below is a separate case. alex reads a whole file rather than
extracted comments, so on a source file it would read code as prose. It stays on Markdown only.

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
that names the actual relationship between the two halves. Do not reach for the one connector
that can join anything to anything.

**Before:** `Watch the PR's merge state at the same time as its checks — main can move while CI
runs, and a clean run can still end in a conflicted PR.`

**After:** "Watch the PR's merge state at the same time as its checks. `main` can move while CI
runs. A clean run can still end in a conflicted PR."

**Before:** `The hook is fully generic — it needs only jq.`

**After:** "The hook is fully generic. It needs only `jq`."

`Microsoft.Dashes` enforces this rule and blocks the build like every other finding. See
[lint-prose-quality.php](../../tools/vale/lint-prose-quality.php)'s own docblock for the full
zero-tolerance policy. It is not an ASD-STE100 rule. The official standard has no opinion on
dashes. It is this project's own addition, on top.

## Inclusive language

`lint-prose-quality.php` also runs [alex](https://github.com/get-alex/alex) for language that
reads as insensitive or inconsiderate: race, gender, ableism, orientation. Every finding it
reports blocks the build, same as every other check here. alex's general-purpose word list
flags plenty of ordinary technical usage (`host`, `kill`, `master`) that is not insensitive in
context. The rule IDs and the profanity source measured to be pure noise never reach that point:
this script drops them outright instead of reporting them for a human to judge. See the
script's own docblock for the measured false-positive rate behind that list.

## No backlog exception

Old prose used to get a pass. A new rule did not apply until someone touched the file for some
other reason. Not anymore. CI runs `bin/lint-prose-quality.php --all --code` on every PR and
every push to `main`. Every tracked file must pass every rule, every time. See ASD-STE100.md's
"Scope" section for the full policy.
