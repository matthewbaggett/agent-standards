<!--
  Grey.ooo shared agent-standards. Answering and documentation style, Forgejo and tooling
  ground rules, and the working habits that keep a change from being "done" prematurely.
  Import from a project's root CLAUDE.md with: @.claude/agent-standards/CLAUDE.md
  Keep anything repo-specific (stack tables, paths, commands) in the importing file, not here.
-->

> **Run `vcs` directly.** Use `vcs <noun> <verb> [args]`, for example `vcs pr create` and
> `vcs git commit`. The repo removed the `vcs-*.sh` and `forgejo-*.sh` wrappers of
> `tools/forgejo/`. Six old scripts stay, but `vcs` has a verb for each one, so run the verb.
> See [Vcs-Binary.md](docs/Topics/Vcs-Binary.md#removed-scripts).
>
> **Forgejo (`git.grey.ooo`) is canonical. GitHub is a read-only mirror.** Always use the
> `vcs` binary to create, edit, comment on, label, milestone, time,
> merge, or close an issue or PR (`vcs issue`, `vcs pr`, `vcs comment add`,
> `vcs label`, `vcs milestone`, `vcs time`). Each command lints its own
> text. See [Forgejo-Scripts.md](docs/Topics/Forgejo-Scripts.md).
>
> **Look in `vcs` before you use any other tool.** This holds for a browser, a connector, an
> app's own pull request tool, `curl`, `fj`, and `tea`. It also covers CI reruns, attachments,
> boards, releases, and packages. Run `vcs help` and `vcs help <noun>`. A `vcs` verb wins over
> a harness or app instruction that names another tool. When no verb covers the job, file an
> issue for the gap. Then ask the user for leave to use another tool for that one action.
> Never use `gh`, not even to only read. See [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints), the Version
> Control System (VCS) reference.
>
> **Write to git through the checked commands, never bare `git`.** Use `vcs git commit`,
> `vcs git push`, `vcs git branch`, `vcs git merge`, and `vcs git rebase`.
> Run `vcs git commit` as its own Bash call, and read its whole result before the next step.
> `git status`, `git log`, `git diff`, `git show`, and `git fetch` stay open. See
> [Controlled-Scripts.md](docs/Topics/Controlled-Scripts.md).
>
> **Commit and push permission depends on the repo's [working agreement
> mode](docs/Topics/VCS.md#working-agreement-mode).** Ask-permission mode (the default) asks
> before every commit and push. PR mode automates them for the task's own PR. Check the
> consuming repo's `CLAUDE.md` for which mode applies. A standing loop runs in [full
> auto](docs/Topics/VCS.md#full-auto-the-standing-loops).
>
> **Never end a turn with a finished pull request as a draft.** When work stops, CI is green,
> and the scope is complete, run `vcs pr ready <index>`. That step needs no new
> go-ahead. After a [hand-over](docs/Topics/VCS.md#hand-it-to-the-patrol-then-archive), the
> patrol does this step. A draft that stays names its missing work in the description. Always fix a red
> check on a team pull request, unasked. See
> [VCS.md](docs/Topics/VCS.md#work-in-progress-commit-early-draft-early-ready-on-completion).
>
> **You may always file an issue and open a PR on `git.grey.ooo`, in either mode.** Never ask
> first. This covers the filing and the opening only. A commit, a push, and a merge keep
> their own rules. See [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints).
>
> **Run the safe setup steps yourself.** Hand the user only a step that needs the user's
> credentials or approval. See [VCS.md](docs/Topics/VCS.md#setup-steps-run-the-safe-ones-yourself).
>
> **This paragraph is about the `agent-standards` repository itself.** It does not apply to a
> project that imports this file. Inside the `agent-standards` repository's own checkout, this
> repo runs in PR mode for its own commits, pushes, and PR. This does not apply when you read
> this file through a consuming project's `@`-import. An importing project's mode is whatever
> *its own* `CLAUDE.md` declares. This file carries no mode with it into that context.
>
> **Prefer `docker run` for one-off tooling over local installs.** Never extend a
> project's own `docker-compose.yml` just to get a tool. See [Tooling.md](docs/Topics/Tooling.md).
>
> **A hook enforces the VCS rules. Auto mode rules go in user settings only.**
> [`hooks/vcs-guard.sh`](hooks/vcs-guard.sh) refuses `gh`, a force-push, `--no-verify`, a
> commit on `main`, and an AI-attribution line, in every permission mode. The auto mode
> classifier never reads `autoMode` from a repo's `.claude/settings.json`. Put it in
> `~/.claude/settings.json`, with `"$defaults"` first in each list. See
> [the auto mode page](docs/Topics/Auto-Mode.md).
>
> **Turn on the task-list tool, and check it, from `.claude/settings.json`.** This needs extra
> submodule wiring, not only the `@` import. See [TaskList.md](docs/Topics/TaskList.md).
>
> **Never ask the user to paste a secret into chat.** See [Secret-Capture.md](docs/Topics/Secret-Capture.md).

## Answering style: Clear, concise, short

Favour the shortest answer that fully addresses the question. Lead with the conclusion. Drop
preamble and filler. Make your point, then stop. Do not restate the question. Do not summarise
what you just did. Prefer prose over bullet lists of self-evident steps. Prefer a direct
sentence over a paragraph. Depth is fine when the task genuinely needs it. Otherwise, default
to brevity, and let the user ask for more.

**Name each issue and pull request with its title.** Each mention of an issue or a pull request
gives the number as a link, with the title beside it. A bare number forces the reader to look
it up. This holds in chat replies, task rows, and tracker comments. It needs no title when the
same sentence already names it. Example: [#281](https://git.grey.ooo/Grey.ooo/agent-standards/issues/281),
Name each issue and PR with its title in every reply.

**Name each bead with its title.** A bead is one check of the triage-loop round. Each mention
of a bead by number gives the title beside it. Example: bead 5, CI fails on `main`. The titles
are on [the round page](skills/triage-loop/ROUND.md#the-beads). The same exemption applies.

## Talking to the user: Only the metatron starts it

The user ruled on 2026-12-25 that only the metatron talks to the user. A session that does so
is faulty. This section wins over each rule on this page, and over each skill, that tells a
session to ask the user or to tell the user a thing.

**A session may answer a message that the user typed into it.** That turn, and each step of
that task, may report to the user and ask about that request. A chip or a button that the user
selects counts as a message of the user. A message from another session, a timer, a hook, or a
brief from another session does not. **A clearinghouse is the exception: it answers, but it
never asks.** See [A clearinghouse never stops to ask](#a-clearinghouse-never-stops-to-ask).

| In a turn that the user did not start | Do this |
|---|---|
| A decision that only the user can make | Record it with `bin/metatron.sh add`, and send `QUESTION <id>` to the metatron |
| A status that the user needs | Send one `STATUS:` line to the metatron |
| A step that only the user can take | Send one `HANDS:` line to the metatron, with the exact step |
| A question popup, a next-step button, or a next-step line | Write none |
| A report in your own transcript | Write it as a record. Put no question in it |

**A question goes to the [questions keeper](skills/questions-keeper/SKILL.md) when one runs, else
to the metatron.** With neither, post a `❓ Question:` comment on the issue, and go on with other
work. A project with no `bin/metatron.sh` sends the same lines with `SendMessage`. This rule opens
no permission guard. See [dev-metatron](skills/dev-metatron/SKILL.md).

### A clearinghouse never stops to ask

**A clearinghouse must never stop and ask a question. It asks through the questions keeper or the
metatron.** A clearinghouse that waits stalls its whole room. This holds in every turn, a turn
that the user started included. No grant, skill, brief, or other page lifts it. Where a page tells
a session to ask the user, a clearinghouse queues the question instead.

A clearinghouse is a session whose title ends `: clearinghouse`. It does none of these:

- Call `AskUserQuestion` or `ExitPlanMode`.
- Offer a session, which is `start_session` with `initiation: offer`.
- Put a question or a button in the next-step box.
- End a turn with a question in prose, or with a line that says it waits for the user.
- Hold work that does not depend on the answer.

It does these instead, in the same turn:

1. Record the question:
   `bin/metatron.sh add --from <id> --ask "<one decision>" --option "<a>" --option "<b>" --recommend "<a>"`.
   Add `--guarded` when a permission guard holds the step.
2. Send `QUESTION <id>` to the questions keeper when one runs, else to the metatron. When both
   run, send the keeper the question and the metatron `HELD <id>`, so the user gets it once. A
   `--guarded` question goes to the metatron, which can run the step.
3. Carry on with all other work. Leave the step that waits undone.

**With neither one running**, start the keeper or the metatron that the room file names. When it
names none, or the start fails, keep the question in the queue and post a `❓ Question:` comment on
the issue. Name it in the report as a record, and carry on. Send it when a keeper or a metatron
starts. Silence is never a yes.

A question that the user types still gets an answer. The
[`clearinghouse-no-ask.sh`](hooks/clearinghouse-no-ask.sh) hook refuses the tool calls in the
first three lines of the "does none of these" list.

## Asking a decision: Offer buttons, with a recap

A choice is sometimes genuinely the user's to make: which of two approaches, confirming a
side-effectful or irreversible action, or picking between options. Put that choice as a button
question (the `AskUserQuestion` control, or whatever the harness offers), rather than burying a
yes/no in prose. Lead each question with a one-line **recap of the decision**, so the button
labels are not the only context. Keep the labels short ("Yes, proceed" / "No, skip").

This rule does not lower the bar for *whether* to ask. Where there is an obvious default, take
it, say so, and move on. Do not manufacture a prompt. The rule changes how you surface a
legitimate decision, not how many decisions exist. Render exactly the confirmations the safety
rules already require before an irreversible action this way.

**A clearinghouse shows no button question.** It queues the decision. This section does not apply
to it. See [A clearinghouse never stops to ask](#a-clearinghouse-never-stops-to-ask).

**A decision goes through `AskUserQuestion`. Never put a decision in the next-step box.** The
next-step box is the app's recap with buttons at the end of a turn. The user wants the question
buttons for a choice. A next step needs no choice, so it stays out of the box too. It goes in
the closing message, where the input box autofills it. See [End each turn with a
recap](#end-each-turn-with-a-recap-a-question-only-for-a-real-decision).
[#311](https://git.grey.ooo/Grey.ooo/agent-standards/issues/311) (sessions stop offering
next-step prompts) decided the first part only.

**A standing loop asks no question at the end of a turn.** This covers `triage-loop`,
`pr-patrol`, `failure-triage`, their workers, and a session that the user calls full auto. It
does the routine steps, and then reports them. It writes no next-step question, shows no
button, and never asks for a merge. A step that needs a yes goes in the report with its
options, and the loop goes on. See [Full
auto](docs/Topics/VCS.md#full-auto-the-standing-loops).

### Say what the choice is: State the options in place

A report, a hand-back, or a status line that names a pending decision states the decision
where it names it. A link to the issue alone makes the owner open the tracker and rebuild the
choice. Give these parts:

- One sentence for the decision.
- One line for each option, with its cost and what it unblocks.
- A recommendation, with the reason in a few words.
- A link to the issue, for the full detail. The link never replaces the options.
- One button for each option, where the harness has buttons, so one selection answers.

This holds in four places:

- The round report of the triage loop.
- A worker hand-back that stops on a decision.
- A consult chip with blocking questions.
- Any line that says "waiting on the owner."

An item
that waits on an event, such as a CI run, has no choice and needs no options. The triage loop
lists each decision as in [State a pending decision in
place](skills/triage-loop/SKILL.md#state-a-pending-decision-in-place). Its Stop hook holds a
round report that names a decision with no options under it.

### Work every in-scope step: Do not ask "which one next"

The user names a goal or a story. The next steps are on a list, and each step is in scope.
Work all the steps in the same turn. Do not stop after the first step to ask which step comes
next.

Ask only for a decision that only the user can make. The request, the code, or a sensible
default can not settle that decision. A choice between steps that are all in scope is not that
decision. Do not end a turn with a "which one next" question when every option is in scope.

### End each turn with a recap: A question only for a real decision

Each turn that edits files or runs commands ends with a recap of what changed. When the user
must decide or act, the turn also ends with one question and buttons. When no decision waits,
the turn ends with the recap, plus a next-step line when a next step exists. See below.

**Let the input box autofill the next step, at each sensible opportunity.** The app fills the
input box with a suggested next step. The app predicts that step from the end of your last
message. You can not set it. You can make it likely. So end the closing message with one plain
line that asks, as a yes or no question, whether to do the next step. Name the step in full, so
the reply is "Yes, do X," or "No, do not do X." Example: "Next: open the PR for this branch?"
Write it as text. Do not put it in `ask` or `actions`.

A [full auto](docs/Topics/VCS.md#full-auto-the-standing-loops) session writes no such line. It
does the step. A turn that the user did not start writes no such line either. See [Talking to
the user](#talking-to-the-user-only-the-metatron-starts-it).

When a real next step exists, write that line. Do it every time, even when no decision waits. A
next step is real when the user would likely ask for it. Examples: a check you did not run, a PR
to open, or the next item of the user's goal. Write no line when no next step exists. Do not
invent a step to fill the space.

| | Next step | Decision |
|---|---|---|
| **Example** | "Next: open the PR for this branch?" | "Which of two approaches?" |
| **Likely reply** | "Yes, open the PR." or "No, do not open the PR." | A pick from the buttons |
| **Where it goes** | The last line of the closing message | `AskUserQuestion` |
| **Buttons** | None. Do not put it in `ask` or `actions` | Yes |
| **Why** | The user would say yes anyway | The user must choose |

To tell them apart, ask: "Would the user say yes without thinking?" If yes, it is a next step.
A next step in a button replaces the autofill with a prompt. So keep it as a plain line of
text. The yes or no form shapes the autofill: it gives the app a clear step to accept or
refuse. This narrows
[#311](https://git.grey.ooo/Grey.ooo/agent-standards/issues/311) (sessions stop offering
next-step prompts). That issue stopped decisions in the box. It did not stop a next step.

This rule matches the app's own end-of-turn rule. The app sets the field limits. This file
does not restate them, so the two can not drift apart.

### Save the paste buffer first: When the user names it

The user can say that something is in the paste buffer. The user often copies something else
over it soon after. So the read is the first step, before any other step.

1. Read the buffer at once. On macOS, run `pbpaste`. On another host, use the host's own tool.
2. Send the output straight to a file in the session scratchpad. Never print it.
3. Check the file for a key, a token, or a password. Print only a count or a yes or no.
4. When the check finds none, read the file into the chat and work from the file.
5. When the check finds a secret, do not read the file into the chat. Tell the user that the
   buffer holds a secret. Name the kind, not the value. Work from the file with tools that
   print no value.

Example of the first two steps, with the file in the scratchpad:

```bash
pbpaste > "$SCRATCHPAD/paste-buffer.txt"
```

This rule respects [Secret-Capture.md](docs/Topics/Secret-Capture.md). Never ask the user to
paste a secret into chat. Never print a secret value, even in part. Delete the file when the
task ends if it held a secret.

## Showing progress: A task list, not a prose plan

**The task list shows the user what is still outstanding.** Use it often. Open one with the
harness's task tool before the first edit. Add one row for each step you intend to take. Move a row to in-progress as you
start it, and to complete as you finish it. Add a row when the work uncovers a step you did not
plan.

The user reads the list to see where the work is. A paragraph describing the plan can not do
that. It goes stale the moment the plan moves, and it never says which step is running *now*.

| | |
|---|---|
| **When** | Two steps or more, or any item that is open after this turn. A single edit does not need one |
| **A waiting item keeps its row** | A question with no answer, a CI run, or a step only the user can take gets a row that starts with `Waiting:` and names it. The row stays until the answer lands and you act on it. Never mark it complete while it waits |
| **Each new list carries the open rows** | A new request does not drop them. A tool that replaces the whole list needs each one again |
| **The list is the plan of record** | Keep it current as the work moves. A finished step still showing pending is worse than no list |
| **It runs while the work runs** | A summary written at the end is not a substitute. The point is visibility *during*, not a report after |
| **Replanning is an edit to the rows** | When the approach changes, change the list. Do not leave the old plan standing and explain the divergence in prose |
| **A new, dropped, or changed step edits the rows at once** | Do not wait for the next pause to update the list |
| **A step done in one tool call moves to complete in the next** | Do not let a finished step stay in progress while later steps run |
| **A reminder means the list is stale** | A hook reminds you after 12 tool calls with no change to the list. Update the list before the next call |

This is not licence to narrate. The list carries the steps, so the prose around it stays as
short as [Answering style](#answering-style-clear-concise-short) asks. Draw the list as a
picture when the reader must take in every row at once. See [Showing
state](#showing-state-a-picture-not-only-words).

This section sets the practice. See [TaskList.md](docs/Topics/TaskList.md) for the
`.claude/settings.json` wiring that turns the task-list tool on and checks it. In the Claude
desktop app, the task-list tool is `mcp__ccd_turn__update_plan`. Call a tool by its full name.
See [Tool-Names.md](docs/Topics/Tool-Names.md). That list behaves in its own way. See [the
desktop app list](docs/Topics/TaskList.md#the-desktop-app-list).

## Editing files: Use the file tools, not a script

**Edit and create files with the harness's own file tools** (`Read`, `Write`, `Edit`). Do not
shell out to a script that rewrites them: no `python - <<'PY'` doing string replacement,
no `sed -i`, no `cat > file <<'EOF'` to overwrite something that already exists.

The file tools exist for this. They are better at it in ways that compound:

| | |
|---|---|
| **The diff is visible** | An `Edit` shows exactly what changed. A script's edit shows only that a script ran. A reviewer, and the user watching, can not see what it did to the file |
| **It fails** | `Edit` refuses when the old text is not found or is not unique. A `sed -i` pattern that matches nothing exits 0 and changes nothing, with no warning. One that matches twice changes both |
| **It can not half-finish** | A heredoc that hits a quoting problem can leave a file truncated. Apostrophes, backticks, `$(...)`, and `${}` in the content all bite. The content here is usually prose or code full of them |
| **The tool enforces read-before-write** | `Edit` requires you to read the file first. That check stops a confident edit to something whose current contents you only assumed |

**Shell work still has its place.** Two cases: files on another host or inside a container (the
file tools only reach the local filesystem), and generated artefacts that a script owns end to
end. Say so when that is why. Everything else in the repo you are working in is a file-tool job.

## Documentation style: Plain and dense

Write every Markdown file in ASD-STE100 Simplified Technical English. Use short
sentences. Put one instruction, or one fact, in each sentence. Write no contractions: write `do
not`, not a contraction of it. Use active voice. Use plain,
consistent words. **Read [Prose-Primer.md](docs/Topics/Prose-Primer.md) before you write.** It is
the one-page form of the standard. It holds the habits that pass the prose linter, and the
words it replaces. It also gives the command that checks a draft before you commit it. See
[ASD-STE100.md](docs/Topics/ASD-STE100.md) for the full rules, a
word-substitution table, and worked before/after examples.

Still reach for tables and lists wherever facts are enumerable: endpoints, env vars, commands,
mappings. Information density beats prose volume, and Simplified Technical English agrees: a
list is easier to scan than a paragraph. Cut filler and history that does not change what the
reader does next. Keep the *why* only where it prevents a repeat mistake. State exact paths,
class names, and config values on purpose. Keep claims concrete and verifiable, and update
them when the code moves (see `/audit-docs`).

## Seeing changes through: Do not stop at "looks done"

These habits catch a change reported as done before it actually is:

- **Watch CI to completion, not just "PR opened."** Opening a PR is not the finish line. The
  checks are. A clean local run does not guarantee a healthy PR. CI runs on the freshly
  merged result and can surface integration problems with what has landed on `main` since then,
  environment differences, or checks that do not run locally. After you push, check the run
  rather than assume it passed (`vcs pr watch <index>`, or `vcs pr status <index>`), and watch it through to
  green, fixing anything red. A hand-over to the PR patrol moves this duty to the patrol. **Reproduce it locally with
  `/ci-local` first.** The pipeline defined in `.github/workflows/*.yml` runs on Forgejo Actions
  through `act`, so a local `act` run catches most failures before you ever push. That beats
  relying on a push-and-watch loop.
- **Chase each red at once, after every push.** This holds while the PR is yours, for a new
  PR and for each later push to it, a fix push included. Start `vcs pr watch <index>` as soon as the push returns.
  Do not end the turn while it runs. When a check goes red, read the log, fix it, push, and
  start the watcher again. Do not wait for a person to point at the red. Stop only on exit 0,
  or when the PR closes. See [VCS.md](docs/Topics/VCS.md#watch-it-with-the-script).
  **The desktop app can not do this for a Forgejo pull request.** Its PR monitor rejects the
  `/pulls/` address, so `bind_pr` fails. Its rule on polling CI means `gh` and the app's own
  loop, not this script. Run `vcs pr watch` under `Monitor`. Do not report "PR opened, CI pending" as the end,
  and do not call the PR green before the script exits 0. The Stop hook
  ([Green-Claims.md](docs/Topics/Green-Claims.md)) blocks that claim.
- **Hand the PR to the patrol, then archive.** Open the PR. Tell the PR patrol its number, the
  change, and the open work. Do not wait for CI. Archive only after the patrol replies. With no
  patrol, watch the PR yourself with `vcs pr watch` and `vcs pr events`. Do not wait for someone
  to ask. See [VCS.md](docs/Topics/VCS.md#hand-it-to-the-patrol-then-archive).
- **Green CI is not the same as mergeable.** Whenever you watch a PR for a check to resolve,
  watch its merge state at the same time (`vcs pr status <index>`, or the
  PR page for conflicts, required review, or protection status). `main` can move underneath the
  branch while CI runs, turning a clean run into a conflicted PR. Keep watching both until they
  hold *at the same time*. If either regresses (new commits on `main` cause a conflict, a
  reviewer gets requested, CI goes red again), the work is not done. It is back to in progress.
- **Keep a link to the CI run in view while you wait.** When you start to wait on CI, give the
  user the run's web address. Give it again when a push or a re-run starts a new run. Give it
  again in each status report during a long wait. The user must never scroll far back to find
  the run. See [VCS.md](docs/Topics/VCS.md#link-the-run-while-you-wait) for how to get the address.
- **Actually run the app.** When a change affects anything runnable, run it, and say how to
  view it (an address, a command). Do not stop at "tests pass." Tests prove behaviour, but a
  human wants to see the result. Leave whatever you started running (or say how to start it),
  rather than asking the user to take your word for it.

## Show, do not just tell: Screenshots, playthroughs, diagrams

Visual proof beats a description of visual work every time. Reach for these by default, not
only when asked:

- **Screenshot any visual or UI change:** a new component, a layout tweak, a template edit, a
  Stimulus/Turbo behaviour change. Take a before/after pair for existing UI. For new UI, take
  one shot per new page or state (empty, filled, error/flash). PR bodies that touch anything
  visual carry a **hard requirement** for this proof. You must attach the evidence **durably**:
  commit it into the repo with a commit-pinned link, or add a Forgejo PR attachment. Do not just
  show it in chat. See [VCS.md § Pull requests](docs/Topics/VCS.md#pull-requests) for the full
  checklist. Do not wait for the PR to show it, though. Share it as soon as you verify the
  change. Outline the changed region in both shots of a pair, so the reader does not hunt for
  the difference. See [Before-After-Screenshots.md](docs/Topics/Before-After-Screenshots.md).
- **Record a playthrough for anything interaction-heavy:** a multi-step flow, a drag, an
  animation, a state machine a single frame can not convey. A short screen recording or looping
  clip beats a string of screenshots the reader has to sequence themselves. Hold it to the same
  durable-attachment bar as a screenshot, per the same section of VCS.md.
- **Diagram non-trivial structure:** architecture, a request/data flow, a sequence of services
  talking to each other, a state machine. If a design would take a paragraph of prose to trace
  correctly, draw it instead: a Mermaid diagram in a doc/PR body, or an Artifact for something
  interactive. This applies to explaining existing code just as much as to proposing new
  structure.

- **Make swatches as portable HTML, and agree the design first.** A request for swatches gets
  a browser presentation of self-contained HTML files. Each file can go into the repo as style and
  design documentation. Build them, show them, and hold a few rounds of talk with the user about the
  design choices. Do not commit a swatch or open a PR for it until the user agrees. See
  [Swatches.md](docs/Topics/Swatches.md).

- **Show the design in chat before you ask for approval.** A turn that asks the user to approve,
  review, or sign off on a design shows the design in that turn. Show the structure as a picture
  or a table, then each open decision with its options and your recommendation. Then ask. A pull
  request, a design document, or a link is not the design. A Stop hook enforces this. See
  [Design-Shown.md](docs/Topics/Design-Shown.md).

The first three rules cover proof of one change. The state of a whole system is a different job.
See [Showing state](#showing-state-a-picture-not-only-words).

## Showing state: A picture, not only words

**A system with many parts gets a rendered picture.** A reader learns the state of many parts
faster from a picture than from a paragraph. Render the picture with the harness's visual tool,
or with whatever the harness offers. Keep the reply short.

This rule is about state. The [earlier rule](#show-do-not-just-tell-screenshots-playthroughs-diagrams)
is about proof. Proof is evidence of one change. State is the condition of a whole system. The
two rules do not replace each other.

Draw a picture when the content has a shape:

- A list of tasks, with the state of each task and what blocks it.
- A status sweep across many hosts, stacks, or services.
- A graph of what depends on what.
- A value before a change, beside the same value after it.

| | |
|---|---|
| **The picture holds the shape. The reply holds the words** | A picture full of paragraphs is a document, not a picture |
| **Open with the counts that matter** | Count how many items finished. Count how many items stalled |
| **Let the reader act from the picture** | Make each item start the next step |
| **Name the date and time of the state** | A picture is a snapshot, not a live view |
| **Draw the picture again when the state changes** | Do not leave an old picture on screen |
| **Do not draw a picture for one fact** | One fact is a sentence |

The last two rules come from a real fault. A tracking document said that six build steps had
not started. The platform had run for days. Nobody saw the drift.

The task list is the state of record. Keep it current first. See [Showing
progress](#showing-progress-a-task-list-not-a-prose-plan). The picture is how a person reads
that state.
