---
name: file-an-issue
description: Take a freetext issue report. Refine it, confirm it with the user, lint every string it will persist for ASD-STE100 compliance, file it in Forgejo, then wake a triage-loop worker already running in this project, or start one in a fresh work chip.
argument-hint: "<freetext>  the issue, in your own words. Refine and confirm it before you file it."
allowed-tools: AskUserQuestion, Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(git *), Bash(./bin/lint-prose.sh *), Bash(bin/find-triage-loop.sh *), Bash(printf *), Bash(date *), Read, Write, Grep, Glob, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__send_message, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task, mcp__claude-in-chrome__tabs_context_mcp, mcp__claude-in-chrome__tabs_create_mcp, mcp__claude-in-chrome__navigate, mcp__claude-in-chrome__javascript_tool
---

`$ARGUMENTS` is a freetext report: a paragraph, a stack trace, or a one-line complaint. Filed
straight through, it becomes the `needs-scoping` blocker `/issue-triage` must stop and untangle
later. It can also become a body a second person can't act on, because nobody asked the
question that would decide it. **This skill's job is to close that gap before the issue reaches
the tracker**, not after.

**This pass authors an issue. It doesn't treat one.** There's no `git commit`, no branch, and no
PR: an issue that implies a code change stays an issue. There's no claim and no ledger row
either. `VCS.md` (this project's version-control-system doc)'s *What gets timed* section claims
work you're about to treat, and nobody treats this yet. The worker that picks up the issue
claims it and times it, in its own turn, per `VCS.md`'s *Claiming work in flight* section.

**Forgejo (`git.grey.ooo`) is canonical. Never use `gh`.** Every write to an issue goes
through a script of `tools/forgejo/`: `forgejo-issue.sh`, and `forgejo-comment.sh` for a
comment id. Each script lints its own text before it sends anything. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) and `docs/Topics/VCS.md`. A read
goes through a read script: `forgejo-issue-list.sh`, `forgejo-pr-list.sh`, or `forgejo-issue-view.sh`.

**Needs, beyond the universal git+Forgejo baseline:** one symlink,
`bin/lint-prose.sh` → `.claude/agent-standards/tools/vale/lint-prose.sh`. That script is the
untracked-prose ASD-STE100 check Phase 4 runs. It takes arbitrary text, from stdin, a file, or
an inline argument. It applies the same house-style rules `lint-prose-quality.php` applies to
tracked files, because an issue title and body are never tracked files. The script is canonical
in `agent-standards`, so a project symlinks it and never writes its own. See that repo's
README, under "Prose-style linting with Vale." A project without the symlink still runs this
skill. Phase 4 just has nothing to invoke, and says so rather than skipping.

## Checklist

The five things this skill must not skip, in order. Everything below is how to do each one.

- [ ] Checked the tracker for a near-duplicate before drafting anything new
- [ ] Asked only what the code and the tracker couldn't answer, capped to one small
      `AskUserQuestion` batch. Asked nothing when the report was already clear enough to file
- [ ] Showed the refined title + body + story board back and got an explicit go-ahead before
      filing
- [ ] Ran **every** string this will persist (title, body, and any comment) through the
      project's untracked-prose lint, if it has one, and fixed every finding it reported
- [ ] Found the running triage-loop worker whose checkout's `origin` is the repo the issue went
      to, and messaged it the repo, the number, and the title only. If none was running,
      started one in a fresh work chip

## Phase 1: Read the report, then read the tracker and the code

Take `$ARGUMENTS` as the raw report. If it's empty, or it's just a title with no detail, ask
what's wrong before doing anything else. There is nothing to refine yet.

**Check for a near-duplicate first.** Filing a second copy of something already tracked
wastes the exact attention this skill exists to protect:

```bash
forgejo-issue-list.sh --state all --query "<key words>"
forgejo-pr-list.sh --state all
```

A close title match, or a PR that clearly targets the same symptom, is a stop. Show it to the
user with `AskUserQuestion`. Ask whether to comment on the existing one or file anyway, because
this is genuinely different. Don't decide either way alone.

**Read enough of the code to sanity-check the report, before you ask the user anything.** This
follows the same rule `/ask-me-questions` Phase 2 uses. If the code already answers a question
the report raises, answer it yourself and cite the `file:line`. Don't spend the user's
attention on something you should have read yourself.

## Phase 2: Ask only what would otherwise become a blocker

**The bar is `/ask-me-questions`'s bar, applied to one issue instead of a tracker sweep.** A
question survives only if it meets three tests: only the user can answer it, the answer
changes what gets built, and skipping it would leave the issue unscoped. Everything else gets
answered inline, not asked: the code answers it, the house style answers it (the project's
`CLAUDE.md`), or both branches build the same thing.

**Most reports need zero questions.** A bug with a clear repro, or a feature request that's
already concrete, is already ready to file. Asking anyway manufactures a prompt this working
agreement explicitly says not to (`CLAUDE.md`, *Asking a decision*: "where there's an obvious
default, take it, say so, and move on"). Don't ask to be thorough. Ask only because you can't
file the issue straight without an answer.

When a question survives:

- **One `AskUserQuestion` call, with 1 to 4 questions.** This is one issue, not a backlog. If
  it takes more than one batch to scope, the report is several issues. Say so, and ask which
  one the user wants filed first, rather than running a multi-round dialog over one report.
- Every option is a real, implementable position with its consequence spelled out. The
  recommended one goes first, labelled `(Recommended)`. Options are mutually exclusive, unless
  the question is genuinely "which of these apply." This is the same bar as `/ask-me-questions`
  Phase 3: don't re-derive it, follow it.
- If the answer comes back as free text through "Other," treat it as the decision.

Write each answer down as you get it. Phase 3 folds them into the body with provenance
(`decided <date>, during filing`). This is the same shape `/ask-me-questions` uses, so a later
reader knows the answer came from the person who gave it, not from a guess.

## Phase 3: Draft it, then validate it with the user before filing anything

Draft the refined **title** and **body**. Use the house shape whenever you infer any part of
the report, rather than take it straight from what the user said. The split is the point:
whoever reads it next knows which half to trust:

```markdown
## Known facts
- <what the user actually said, tightened> — reported by the user, <date>
- <a fact you verified while reading the code> (`src/Foo/Bar.php:42`)
- <an answer from Phase 2, if any> — decided <date>, during filing

## What stays open
- <anything genuinely still open, and why it wasn't worth a question — see Phase 2>

## Done when
- [ ] <an observable outcome, not "investigate X">
- [ ] <the check that proves it: a test name, a command, a URL>
```

**Pick the story board in the draft.** Read the repo's `docs/story-boards.md`, the story table
that [Story-Boards.md](../../docs/Topics/Story-Boards.md) asks each consuming repo to keep.
Pick the board whose story the issue moves forward. Extend a story. Never start a near copy
of one. When no story fits, say so in the recap, and offer "Start a new story" as a choice in
the go-ahead question. Don't start the board yourself. The triage session asks the human, and
starts it. A one-off operational task can go on the repo's exempt list instead. Say that too.
A repo with no `docs/story-boards.md` has no boards yet. Skip the pick, and say so.

A report that's fully concrete, with a clear repro and a small fixed scope, doesn't need the
three-heading shape forced onto it. Plain prose is fine when there's no known fact or open
question to split. Keep `Done when` observable either way. "Fix the mailer" isn't a
completion criterion. "A queued message reaches the test mailbox and an E2E test asserts it" is.

**Lint the draft before you show it.** Write the draft body to a scratch file. Run
`./bin/lint-prose.sh <draft path>` on it, and run it again on the title text. Fix every
finding and run it again. Show the draft only when the lint exits 0. Phase 4 lints the text
a second time. This step stops the user from approving text that Phase 4 then rejects.

**Then show the draft back and get an explicit go-ahead. This is the validation step, and it
isn't the same as Phase 2's questions.** Phase 2 fills gaps only the user can fill. This step
confirms the *filled-in* result is what they meant, before it becomes a tracker entry nobody
un-files casually. Write one line recapping what's about to happen, then show a button
(`AskUserQuestion`, per `CLAUDE.md`'s *Asking a decision*):

> About to file **"`<refined title>`"** on the **`<story>`** board: `<one-sentence recap of
> the body>`.

| Option | Meaning |
|---|---|
| File it (Recommended) | The draft is right. Move to Phase 4. |
| Adjust it | Take the correction, redraft, and ask again. Don't guess at the fix. |

Never skip this to save a round trip: a filed issue is a persisted string in someone else's
tracker, not a draft in this conversation.

## Phase 4: Lint every string this will persist

**Title, body, and any comment this pass posts all go through the project's untracked-prose
linter before they're posted.** There are no exceptions, because none of them are a tracked
file yet. `lint-prose-quality.php` (this submodule's `tools/vale/`, symlinked into a consuming
project's `bin/`) only ever reads paths already in the tree (`docs/**`, `CLAUDE.md`,
`README.md`). An issue title and body have no file at all until `forgejo-issue.sh` creates
them.
`lint-prose.sh` covers that gap. It uses the same Vale config as `lint-prose-quality.php`, needs
no git history, and takes arbitrary text instead of a path.

**The script is canonical in this submodule, at `tools/vale/lint-prose.sh`.** A consuming
project symlinks it into `bin/lint-prose.sh` and writes no script of its own. Don't copy it,
and don't write a replacement. One linter and one rule set apply everywhere. If the current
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

(This invocation is the same in every project that has the symlink, because every project runs
the same script.)

- **Any finding stops the file. Zero-tolerance, no advisory tier.** Rewrite the flagged
  sentence and re-lint. Don't file over a real violation. If `CLAUDE.md` already names a
  deliberate house-style exception (this skill's own source repos have a standing example:
  spaced em dashes), say so once instead of rewriting around it.
- **The script failing to run at all (missing a dependency, no such script) isn't a pass. It's
  the check not having run.** Say so, try to get it running (install the missing dependency),
  or tell the user that nobody linted the text before you filed it.
- **No `bin/lint-prose.sh` in this project at all** is a real, statable outcome, not a silent
  skip. Say that Phase 4 had nothing to run. Name the missing symlink, so the gap is visible
  rather than assumed away.

Lint the title and body on their own. A short title still runs fine through the inline-text
form (`./bin/lint-prose.sh "the title text"`). Linting them together hides which one a finding
belongs to.

**Any comment this issue gets from this pass goes through the same check before
`forgejo-issue.sh comment`, for the same reason: it's persisted text with no file behind it
either.** This covers a note on why you filed a near-duplicate anyway, or a provenance line for
an answered question that didn't fit the body. The script lints the text a second time, and
sends nothing on a finding. This pass still lints first, so a finding shows before the
go-ahead and not after it.

## Phase 5: File it

Write the body to a scratch file first, and pass it by reference. Inline heredocs and quoted
`--body` strings break on apostrophes, backticks, and `$(...)`, and issue prose reliably
contains all three:

```bash
forgejo-issue.sh create "<linted title>" --body-file "$SCRATCH/issue-body.md"
```

The script prints the index and the address, tab-separated. It lints the title and the body
again, and sends nothing on a finding (exit 65). See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-issuesh).

- **Apply a label only when an existing one is an obvious, confident match.** Run
  `forgejo-label.sh list` first, and reuse a label. Never mint one on the spot. When nothing
  is a clear fit, leave the issue unlabelled. To apply one, run `forgejo-issue.sh label <idx>
  --add "<label>"`. Labelling is triage's job as much as filing's, and a wrong guess here is
  noise the next `/issue-triage` pass has to undo.
- **Leave the milestone alone.** Assigning waves is `/issue-triage` Phase 3's call, made
  across the whole backlog's ordering. Picking one here risks minting a near-duplicate wave, or
  misordering the issue relative to work this pass never looked at.
- **Put it on the story board you picked.** There's no API for boards. Use the add route in a
  logged-in Claude-in-Chrome tab, with the issue's internal `.id`, not its `#N`. The create
  script doesn't print the `.id`. Read it from column 6 of the header row of
  `forgejo-issue-view.sh <idx>`. [Story-Boards.md](../../docs/Topics/Story-Boards.md)
  has the route. The card lands
  in Backlog. Don't move it. Only the triage session moves cards. With no logged-in tab, say
  so in the output. The ward's next board check finds the issue and places it.
- **Capture the index and the full address** from the output of `forgejo-issue.sh create`
  (`https://git.grey.ooo/<owner>/<repo>/issues/<idx>`). Phase 6 needs both. From here on, name
  every index as a link, never as a bare `#<n>`, because nothing resolves that outside a
  Forgejo text field.

## Phase 6: Wake this project's triage-loop, or start one

**One worker treats the tracker for this project at a time. This phase makes sure the new
issue reaches it instead of sitting until the next scheduled sweep.**

**Find the triage loop that runs in the same working directory as this session. Message that one
session and no other.** The script `bin/find-triage-loop.sh` makes that choice. It matches a
session on its project root, the `cwd` with any `.claude/worktrees/<name>` suffix removed. The
repository slug is a second check inside the script and is never the match. A slug match picks
every checkout and every worktree of one repository. That's how one message went to every
triage-loop session on the machine. Never list sessions and pick one on your own.

1. **Take the target repo from the create response.** The full address from Phase 5 holds it:
   `https://git.grey.ooo/<owner>/<repo>/issues/<idx>`. Call this the *target slug*.
2. **Choose the project root.** Use this session's own working directory when its `origin`
   remote has the target slug. When the issue went to a different project, use the root of a
   local checkout of that project instead. Find that checkout as step 5 describes. The script
   reads the slug with `git remote get-url origin`.
3. **List the sessions, and feed them to the script.** Call
   `mcp__ccd_session_mgmt__list_sessions`. Raise `limit` if the default doesn't cover enough
   history. Give the JSON it returns to the script with no change. Paste the JSON into a
   quoted heredoc:

   ```bash
   bin/find-triage-loop.sh "<project root>" <<'JSON'
   [{"sessionId":"local_abc","cwd":"/path/to/project","title":"Triage loop 3","branch":"triage-loop-3","lastActivityAt":"2026-10-08T08:42:56.390Z","isArchived":false}]
   JSON
   ```

   The script reads `sessionId`, `cwd`, `title`, `branch`, `lastActivityAt` and `isArchived`.
   It also takes tab-separated lines with those six fields. The script prints one session id,
   or nothing. Nothing means no triage loop runs here. It skips a session whose `isArchived`
   is `true`, because `send_message` refuses an archived session. With two matches it prints
   the latest and says `chose 1 of 2` on stderr. Mention that in your output. Exit 3 with a
   warning on stderr means the input was bad. Check what you pasted. Don't read that as "no
   triage loop".
4. **If the script printed an id, message that session and only that one.** Send the target
   slug, the index, and the title only. Never send the body. The worker re-reads the tracker
   itself on its next round. A second copy of the report in a chat message is exactly the
   duplication this skill's own Phase 1 checked for. The worker uses the slug to check that the
   message is for its own repo. See `/triage-loop`'s *A new-issue message* section.

   ```text
   mcp__ccd_session_mgmt__send_message
     session_id: <the id the script printed>
     message: "New issue filed in <owner>/<repo>: #<idx> <refined title>: <full URL>. Pick it up on your next ward round."
   ```

   One `send_message` call for each filed issue. Never loop over the other sessions.

   A matching session that isn't currently `isRunning` is still the right target.
   `send_message` queues behind its current turn, or the next time its `/loop` fires, rather
   than failing. That's the intended fallback, not a reason to spawn a second worker on the
   same project.
5. **If you find none, start one in a fresh work chip.** Don't start a background worker: this
   should be a standing loop the user can see and stop, not unattended treatment of the tracker.
   Start the chip with `/triage-loop interactive`, because a bare `/triage-loop` runs auto. Skip this step entirely on a project that
   hasn't adopted `/triage-loop`. Say that you filed the issue, and that this project runs
   nothing else to pick it up automatically. Skip it too when no local checkout of the target
   repo exists. The project root for the chip is a checkout whose `origin` matches the target
   slug: `git -C "<root>" remote get-url origin` ends in `<owner>/<repo>` or `<owner>/<repo>.git`. Say that you found no checkout, and start nothing.

   ```text
   mcp__ccd_session__spawn_task
     title: "Run the triage loop for <repo>"
     tldr: "Filed #<idx> <refined title> and no triage-loop worker was running for this
            project — this starts one on a timer so it and the rest of the backlog get worked."
     prompt: "Run `/loop 30m /triage-loop` in <project root>, per that skill's own
              recommendation for pacing a ward round against this repo's CI turnaround. The
              issue that prompted this: #<idx> <refined title> — <full URL>."
   ```

   Call `spawn_task` before `dismiss_task` when this pass replaces an earlier chip it can see.
   Never do the reverse, or a selection lands on nothing between them.

## Output

Lead with what actually happened, not the phases run to get there:

1. **Filed:** the issue as a link, its title, whether it carries a label, and its story board
   as a link. Or say why it's on no board yet.
2. **Asked:** the questions from Phase 2 and how the user answered them, or "none: the report
   was already ready to file" when Phase 2 asked nothing.
3. **Linted:** clean, or what got fixed, or "nothing to run" if this project has no
   untracked-prose check.
4. **Notified:** the one session id the script printed (link it) and confirmation that you
   messaged it the slug, the index, and the title only. Say so when the script chose 1 of 2. **Or** the new work chip's title. **Or** that
   this project hasn't adopted `/triage-loop`, or has no local checkout. These are different
   outcomes, and the user needs to tell them apart.

Don't recap the phases themselves. The four lines here are the report.
