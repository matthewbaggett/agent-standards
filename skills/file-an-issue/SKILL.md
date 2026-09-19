---
name: file-an-issue
description: Take a freetext issue report, refine and confirm it with the user, lint every string it will persist against ASD-STE100, file it in Forgejo, then wake a triage-loop worker already running in this project or start one in a fresh work chip
argument-hint: "<freetext>  the issue, in your own words — refined and confirmed before anything is filed"
allowed-tools: AskUserQuestion, Bash(tea *), Bash(git *), Bash(./bin/lint-prose.sh *), Bash(date *), Read, Write, Grep, Glob, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__send_message, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task
---

`$ARGUMENTS` is a freetext report — a paragraph, a stack trace, a one-line complaint. Filed
straight through, that becomes exactly the `needs-scoping` blocker `/issue-triage` has to
stop and untangle later, or a body a second person can't act on because the question that
would decide it never got asked. **This skill's job is to close that gap before the issue
ever reaches the tracker**, not after.

**This pass authors an issue. It doesn't treat one.** No `git commit`, no branch, no PR — an
issue that implies a code change stays an issue. No claim, no ledger row: VCS.md's *What gets
timed* claims work you're about to treat, and nobody is treating this yet — the worker that
picks it up claims and times it, in its own turn, per VCS.md's *Claiming work in flight*.

**Forgejo (`git.grey.ooo`) is canonical. Use `tea`, never `gh`** — see
`docs/Topics/VCS.md`.

**Needs, beyond the universal git+Forgejo+`tea` baseline:** one symlink,
`bin/lint-prose.sh` → `.claude/agent-standards/tools/vale/lint-prose.sh`. That script is the
untracked-prose ASD-STE100 check Phase 4 runs. It takes arbitrary text (stdin, a file, or an
inline argument) and applies the same house-style rules `lint-prose-quality.php` applies to tracked
files, because an issue title and body are never tracked files. The script is canonical in
`agent-standards`, so a project symlinks it and never writes its own. See that repo's README,
"Vale-based ASD-STE100 linting". A project without the symlink still runs this skill. Phase 4
just has nothing to invoke, and says so rather than skipping silently.

## Checklist

The five things this skill must not skip, in order. Everything below is how to do each one.

- [ ] Checked the tracker for a near-duplicate before drafting anything new
- [ ] Asked only what the code and the tracker can't answer, capped to one small
      `AskUserQuestion` batch — and asked nothing when the report was already actionable
- [ ] Showed the refined title + body back and got an explicit go-ahead before filing
- [ ] Ran **every** string this will persist — title, body, and any comment — through the
      project's untracked-prose lint (if it has one), fixed every blocking finding, and read
      (not skimmed) every advisory one
- [ ] Found this project's running triage-loop worker and messaged it the new issue by
      title/number only — or, if none is running, started one in a fresh work chip

## Phase 1 — Read the report, then read the tracker and the code

Take `$ARGUMENTS` as the raw report. If it's empty, or it's just a title with no detail, ask
what's wrong before doing anything else — there is nothing to refine yet.

**Check for a near-duplicate first.** Filing a second copy of something already tracked
wastes the exact attention this skill exists to protect:

```bash
tea issues list --state all --fields index,title,labels
tea pulls  list --state all --fields index,title,labels
```

A close title match, or a PR whose body clearly targets the same symptom, is a stop: show it
to the user (`AskUserQuestion` — comment on the existing one, or file anyway because this is
genuinely different) rather than deciding either way alone.

**Read enough of the code to sanity-check the report before asking the user anything.** Same
rule `/ask-me-questions` Phase 2 uses: if the code already answers a question the report
raises, answer it yourself and cite the `file:line` — don't spend the user's attention on
something you were supposed to go and read.

## Phase 2 — Ask only what would otherwise become a blocker

**The bar is `/ask-me-questions`'s, applied to one issue instead of a tracker sweep**: a
question survives only if it's answerable only by the user, changes what gets built, and
would leave the filed issue unscoped if it went unasked. Everything else — the code answers
it, the house style answers it (the project's `CLAUDE.md`), or both branches build the same
thing — gets answered inline, not asked.

**Most reports need zero questions.** A bug with a clear repro, or a feature request that's
already concrete, is already actionable — asking anyway manufactures a prompt this working
agreement explicitly says not to (`CLAUDE.md`, *Asking a decision*: "where there's an obvious
default, take it, say so, and move on"). Don't ask to be thorough. Ask because the issue
can't be filed straight without an answer.

When a question survives:

- **One `AskUserQuestion` call, 1–4 questions.** This is one issue, not a backlog — if it
  takes more than one batch to scope, the report is really several issues. Say so and ask
  which the user wants filed first, rather than running a multi-round dialog over one report.
- Every option is a real, implementable position with its consequence spelled out, the
  recommended one first and labelled `(Recommended)`, mutually exclusive unless the question
  is genuinely "which of these apply." Same bar as `/ask-me-questions` Phase 3 — don't
  re-derive it, follow it.
- If the answer comes back as free text through "Other," treat it as the decision.

Write each answer down as you get it — Phase 3 folds them into the body with provenance
(`decided <date>, during filing`), the same shape `/ask-me-questions` uses so a later reader
knows the answer came from the author, not from a guess.

## Phase 3 — Draft it, then validate it with the user before filing anything

Draft the refined **title** and **body**. Use the house shape when any part of the report is
inferred rather than stated outright — the split is the point, so whoever reads it next knows
which half to trust:

```markdown
## What is established
- <what the user actually said, tightened> — reported by the user, <date>
- <a fact you verified while reading the code> (`src/Foo/Bar.php:42`)
- <an answer from Phase 2, if any> — decided <date>, during filing

## What is *not* established
- <anything genuinely still open, and why it wasn't worth a question — see Phase 2>

## Done when
- [ ] <an observable outcome, not "investigate X">
- [ ] <the check that proves it: a test name, a command, a URL>
```

A report that's fully concrete (a clear repro, a small fixed scope) doesn't need the
three-heading shape forced onto it — plain prose is fine when there's nothing established/not-
established to split. Keep `Done when` observable either way: "fix the mailer" isn't a
completion criterion, "a queued message reaches the test mailbox and an E2E test asserts it"
is.

**Then show the draft back and get an explicit go-ahead — this is the validation step, and
it isn't the same as Phase 2's questions.** Phase 2 fills gaps only the user can fill. This
confirms the *filled-in* result is what they meant, before it becomes a tracker entry nobody
un-files casually. One line recapping what's about to happen, then a button
(`AskUserQuestion`, per `CLAUDE.md`'s *Asking a decision*):

> About to file **"`<refined title>`"** — `<one-sentence recap of the body>`.

| Option | Meaning |
|---|---|
| File it (Recommended) | The draft is right. Move to Phase 4. |
| Let me adjust it | Take the correction, redraft, ask again — don't guess at the fix. |

Never skip this to save a round trip: a filed issue is a persisted string in someone else's
tracker, not a draft in this conversation.

## Phase 4 — Lint every string this will persist

**Title, body, and any comment this pass posts all go through the project's untracked-prose
linter before they're posted — no exceptions, because none of them are a tracked file yet.**
`lint-prose-quality.php` (this submodule's `tools/vale/`, symlinked into a consuming project's
`bin/`) only ever reads paths already in the tree (`docs/**`, `CLAUDE.md`, `README.md`). An
issue title and body have no file at all until `tea` creates them. `lint-prose.sh` covers that
gap — same Vale config as `lint-prose-quality.php`, no git history needed, fed arbitrary text instead
of a path.

**The script is canonical in this submodule, at `tools/vale/lint-prose.sh`.** A consuming
project symlinks it into `bin/lint-prose.sh` and writes no script of its own. Don't copy it,
and don't write a replacement — one linter and one rule set apply everywhere. If the current
project has no `bin/lint-prose.sh`, the fix is the symlink:

```bash
ln -s ../.claude/agent-standards/tools/vale/lint-prose.sh bin/lint-prose.sh
```

```bash
./bin/lint-prose.sh <<'EOF'
<the refined title>
EOF

./bin/lint-prose.sh <<'EOF'
<the refined body>
EOF
```

(The invocation above is the same in every project that has the symlink, because every project
runs the same script.)

- **A blocking finding (any `ASD-STE100.*` rule) stops the file.** Rewrite the flagged
  sentence and re-lint — don't file over a real violation.
- **A clean exit can still carry advisory notes, and every one of them needs a decision, not
  a skim.** Fix the ones that are genuinely a passive sentence, a run-on, or an undefined
  acronym. For the rest, have the specific, deliberate reason it stays (this project's own
  `CLAUDE.md` may already name one — spaced em dashes are the standing example in the repos
  this skill was built against) and say so once. "N advisory notes, ignored" isn't a clean
  pass.
- **The script failing to run at all (missing a dependency, no such script) isn't a pass —
  it's the check not having run.** Say so, try to get it running (install the missing
  dependency), or tell the user the text was never linted before it was filed.
- **No `bin/lint-prose.sh` in this project at all** is a real, statable outcome, not a silent
  skip. Say that Phase 4 had nothing to run. Name the missing symlink, so the gap is visible
  rather than assumed away.

Lint the title and body **separately** — a short title still runs through the inline-text
form (`./bin/lint-prose.sh "the title text"`) fine, and linting them together hides which one
a finding belongs to.

**Any comment this issue gets from this pass** — a note on why a near-duplicate was filed
anyway, a provenance line for an answered question that didn't fit the body — goes through
the same check before `tea comments add`, for the same reason: it's persisted text with no
file behind it either.

## Phase 5 — File it

Write the body to a scratch file first and pass it by reference — inline heredocs and quoted
`--description` strings break on apostrophes, backticks and `$(...)`, and issue prose reliably
contains all three:

```bash
tea issues create --title "<linted title>" --description "$(cat "$SCRATCH/issue-body.md")"
```

- **Apply a label only when an existing one is an obvious, confident match.**
  `tea labels list` first. Reuse, never mint on the spot. When nothing's a clear fit, leave it
  unlabelled — labelling is triage's job as much as filing's, and a wrong guess here is noise
  the next `/issue-triage` pass has to undo.
- **Leave the milestone alone.** Assigning waves is `/issue-triage` Phase 3's call, made
  against the whole backlog's ordering — picking one here risks minting a near-duplicate wave
  or misordering it against work this pass never looked at.
- **Capture the index and the full URL** from the create response
  (`https://git.grey.ooo/<owner>/<repo>/issues/<idx>`) — Phase 6 needs both, and every index
  named from here on is a link, never a bare `#<n>` (nothing resolves that outside a Forgejo
  text field).

## Phase 6 — Wake this project's triage-loop, or start one

**One worker treats the tracker for this project at a time. This phase makes sure the new
issue reaches it instead of sitting until the next scheduled sweep.**

1. **Compute this project's root.** A worktree session's `cwd` is
   `<project-root>/.claude/worktrees/<name>`. Strip that suffix (or use `cwd` as-is if it has
   no `.claude/worktrees/` segment — a session running in the main checkout).
2. **List sessions and filter to this project.** `mcp__ccd_session_mgmt__list_sessions` (raise
   `limit` if the default doesn't cover enough history), keep only entries whose `cwd` starts
   with that project root.
3. **Find the triage-loop worker among them** — a title matching `/triage.?loop/i` (attended
   or `auto`), or a branch matching `/triage-loop/i`. If several match, take the most recently
   active (`lastActivityAt`).
4. **If one is found — message it, index and title only, never the body.** The worker
   re-reads the tracker itself on its next round. A second copy of the report in a chat
   message is exactly the duplication this skill's own Phase 1 checked for.

   ```text
   mcp__ccd_session_mgmt__send_message
     session_id: <the matched session>
     message: "New issue filed: #<idx> <refined title> — <full URL>. Pick it up on your next ward round."
   ```

   A session found but not currently `isRunning` is still the right target — `send_message`
   queues behind its current turn (or the next time its `/loop` fires) rather than failing.
   That's the intended fallback, not a reason to spawn a second worker on the same project.
5. **If none is found — start one in a fresh work chip**, not a background worker: this is a
   standing loop the user should see and be able to stop, not unattended treatment of the
   tracker (`/triage-loop`'s own attended-by-default rule). Skip this step entirely on a
   project that hasn't adopted `/triage-loop` — say the issue is filed and there's nothing
   else this project runs to pick it up automatically.

   ```text
   mcp__ccd_session__spawn_task
     title: "Run the triage loop for <repo>"
     tldr: "Filed #<idx> <refined title> and no triage-loop worker was running for this
            project — this starts one on a timer so it and the rest of the backlog get worked."
     prompt: "Run `/loop 30m /triage-loop` in <project root>, per that skill's own
              recommendation for pacing a ward round against this repo's CI turnaround. The
              issue that prompted this: #<idx> <refined title> — <full URL>."
   ```

   `spawn_task` before `dismiss_task` when this pass is replacing an earlier chip it can see —
   never the reverse, or a click lands on nothing in between.

## Output

Lead with what actually happened, not the phases run to get there:

1. **Filed** — the issue as a link, its title, and whether it carries a label.
2. **Asked** — the questions from Phase 2 and what was answered, or "none — the report was
   already actionable" when Phase 2 asked nothing.
3. **Linted** — clean, or what was fixed, or what advisory note was kept on purpose and why,
   or "nothing to run" if this project has no untracked-prose check.
4. **Notified** — the matched triage-loop session (link it) and that it was messaged
   index-and-title-only, **or** the new work chip's title, **or** that this project hasn't
   adopted `/triage-loop` — three different outcomes the user needs told apart.

No recap of the phases themselves — the four lines above are the report.
