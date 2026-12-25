# Prose primer: Pass the checks the first time

Read this before you write prose for this repo. It is the short form of
[ASD-STE100.md](ASD-STE100.md) and [Prose-Quality.md](Prose-Quality.md). Those two files hold
the full rules and the reasons. This one holds the habits that keep CI green.

The checks are strict. Every finding blocks the build. There is no advisory tier, and no pass
for old text. A draft that reads like ordinary model output fails on the first run. Most of the
fixes are small. Make them while you write, not after CI marks the branch red.

**In scope:** every Markdown file (`**/*.md`), and
tracker prose (an issue body, a PR body, a comment). See
[ASD-STE100.md](ASD-STE100.md#scope) for the full scope.

## Habits that keep the checks quiet

| Habit | What it means |
|---|---|
| One fact or one step in each sentence | Split a long sentence in two. Do not join two ideas with `and` |
| Short sentences | About 20 words. The check warns over 30 |
| Short, plain words | The metrics count syllables. `use` beats `utilize`. `start` beats `commence` |
| Active voice | Name the actor. Write `CI runs the check`, not `the check is run by CI` |
| No contractions | The check bans them. Write `do not`, `is not`, `it is`, `can not`. A possessive such as `the user's file` stays legal |
| Second person, or no person | Write `run the test`. Do not write `we run the test` or `I ran the test` |
| Sentence case in a heading | Only the first word takes a capital. A word after a colon takes one too |
| No end punctuation in a heading | Drop the trailing full stop |
| No dash, no semicolon | Use two sentences, a comma, a colon, or parentheses |
| Spell out an acronym once | Write `Version Control System (VCS)`, then use the short form |
| Plural nouns, not `(s)` | Write `the files`. `(s)` is a blocking finding |
| No ellipsis, no `and so on` | Name the rest, or stop the sentence |

## Readability limits

The `Readability` style measures the whole file, not one line. A single dense paragraph pushes
a clean file over the limit. Short sentences and short words are the only fix.

| Metric | Limit |
|---|---|
| Flesch reading ease | Over 70 |
| Flesch-Kincaid grade | Under 8 |
| Automated Readability Index | Under 8 |
| Coleman-Liau grade | Under 9 |
| Gunning-Fog index | Under 10 |
| `SMOG` grade | Under 10 |
| `LIX` score | Under 35 |

## Words the checks replace

The first group comes from ASD-STE100. The rest come from the Microsoft style.

| Do not write | Write |
|---|---|
| `utilize`, `leverage` | `use` |
| `in order to` | `to` |
| `prior to`, `subsequent to` | `before`, `after` |
| `approximately` | `about` |
| `sufficient` | `enough` |
| `commence` | `start` |
| `ensure` | `make sure` |
| `obtain` | `get` |
| `however` | `but` |
| `and/or` | `and`, or `or`. Pick one |
| `e.g.`, `i.e.` | `for example`, `that is` |
| `backend` | `back end`, or name the service |
| `auto-scaler` | `autoscaler`. Do not hyphenate after `auto` |
| `simply-named`, any `-ly-` word pair | Drop the hyphen |

## Words that read as insensitive

`alex` checks for this, and its findings block too. The common ones in technical prose:

| Do not write | Write |
|---|---|
| `master` (of a branch, a process, a node) | `main`, `primary`, `lead` |
| `sanity check` | `quick check`, `smoke test` |
| `dummy` (data, record, value) | `placeholder`, `stub`, `test double` |
| `crazy`, `insane` | Name the real problem |
| `he`, `she` for a general reader | `you`, or `they` |

`just`, `simple`, `obvious`, `clearly`, `easy`, and `host` are exempt. The script drops those
rule IDs because they measured as noise. Every other `alex` rule blocks.

## Triggers that surprise first drafts

Three checks catch more first drafts than the rest. Each one has an exact rule.

**Passive voice.** The check matches any form of `be` followed by a word that ends in `-ed`, or
by an irregular participle such as `built`, `set`, `run`, `sent`, `kept`, `given`. `The disk is
full` passes. `The disk is mounted`, `is offered`, `were fixed`, and `been tested` fail. Say
who does the action: `the host mounts the disk`.

**The A-Z word list.** The Microsoft style blocks these words. The message starts with
`Verify your use of`:

| Do not write | Write |
|---|---|
| `set the`, `set a`, `set your` | `configure the`, `choose the`, `put the` |
| `alias` | `second name`, `nickname` |
| `allows` | `lets` |
| `against` | `compare with`, `check on` |
| `alert`, `alarm` | `warning`, `notice`, `page` |
| `author` | `write`, `creator` |
| `above` | `earlier`, or name the section |
| `as well as` | `and` |
| `sample`, `beta`, `specify`, `assure`, `insure` | `example`, `name`, `state` |

**Acronyms.** Any run of three to five capital letters needs a definition in the same file.
The words before the parentheses must start with a capital: `Preboot Execution Environment
(PXE)`. A lowercase definition does not count. A definition in another file does not help. A
name in a code span needs none. A short form in the exception list of
`tools/vale/styles/Microsoft/Acronyms.yml` needs no definition.

## Check it before you commit

Run the linter yourself. Do not learn about a finding from a red pipeline.

```bash
./bin/lint-prose-quality.php --all --code
```

That is the same command this repo's CI runs. A consuming project runs it the same way, from its
own `bin/` symlink. Two other modes help while you work:

| Command | Use it for |
|---|---|
| `./bin/lint-prose-quality.php --base origin/main` | Only the lines your branch adds. Uncommitted lines count too. Faster |
| `./bin/lint-prose-quality.php --file <path>` | One file, in full. Use it for a scratch file |

Tracker prose needs the `--file` mode. Write the issue body, the PR body, or the comment to a
scratch file first. Lint it. Fix every finding. Then give the file to `vcs` with `--body-file`. The body never
becomes a tracked file, so no other mode reaches it.

`alex` needs one install before the first run:

```bash
npm --prefix tools/alex ci
```

To use alex from a different directory, set `ALEX_ROOT` to the directory that holds its
`node_modules/`. The `php8.5-tools` runner image holds alex at `/opt/alex`. A job in that
image sets `ALEX_ROOT=/opt/alex` and needs no install.

The script skips the inclusive-language check, with a note, when that install is absent. CI
always runs it. A local run that skips it can still fail in CI.

## When a rule looks wrong

Rewrite the sentence first. A finding is faster to fix than to argue with. The
rules exist to stop a debate about wording in review.

Two cases justify a change to the rules instead:

- A Technical Name the style can not know about. Add it to the exception list in the style file,
  under `tools/vale/styles/`. `Microsoft/Acronyms.yml` already carries this repo's own names.
- A rule that only ever fires on correct text. Measure the false-positive rate first. Then drop
  the rule in `tools/vale/vale.ini` or in the script, with a comment that says why.

Do not add an inline suppression to make one file quiet. See
[Prose-Quality.md](Prose-Quality.md#no-backlog-exception) for the policy.
