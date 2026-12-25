---
name: unblock
description: Find each blocker that waits on the user, sort it into feedback (a decision, an approval, a taste call) and remote hands (a step only the user can do, such as a browser-only action, an admin setting, a secret, a device, or a download approval). Print one table with the context, show each picture the user must see, then ask each feedback item as a popup, give each hands item as exact steps, check the result, and write it back. Use when the user types /unblock, asks what is blocking or what you need from them, or when work stalls on the user.
argument-hint: "[scope]  optional: a PR or issue index, or a topic, to narrow the search"
allowed-tools: AskUserQuestion, SendUserFile, mcp__visualize__read_me, mcp__visualize__show_widget, Bash(vcs *), Bash(git *), Bash(date *), Read, Grep, Glob, Edit, Write, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__search_session_transcripts
---

Find the work that waits on the user, and get it moving in one sitting. Two kinds of item wait on
the user:

| Kind | Meaning | Example |
|---|---|---|
| **Feedback** | A decision, an approval, or a taste call that only the user can make | Merge a PR, pick a zero-balance rule, approve a layout |
| **Hands** | A step that only the user can do, because the agent has no access or no right | A step in a logged-in browser tab, an admin setting, a secret, a plug-in device, a download approval |

`/ask-me-questions` is the sibling skill. It harvests unknowns from the tracker and the code,
and it writes scoping answers back into issue bodies. This skill sweeps what blocks work **now**,
across the session, the room, and the tracker. It adds the hands items that `/ask-me-questions`
never covers.

**The deliverable is a short wait.** The user answers or acts once. Every item then has a
checked result. A pass that prints a table and asks nothing has done nothing.

**This pass never does the hands itself.** It never approves its own request, never widens a
grant, and never looks for a way round a block. A refusal by the harness is an item for the
user. Quote it. Do not retry another route.

**Forgejo (`git.grey.ooo`) is canonical. Never use `gh`.** Write to the tracker only with
`vcs`. This pass takes no commit permission and makes no commit.

**Argument `$1` (optional):** a PR or issue index, or a topic. Empty means the whole session.

## Phase 1: Find what waits on the user

Read every source. Record each item as: **what it needs, where it came from, and what stays
blocked while it waits.**

| Source | How to find it |
|---|---|
| The conversation | Your own last open question, each "waiting on you" line you wrote, and each popup the user passed over |
| The task list of this session | Rows that name a decision or an action of the user |
| The room | `.claude/dev-session.yaml` and the linked sessions. `list_sessions` shows each session. Read each `QUESTION` line and each `STATE` line that says it waits on the user |
| Held pull requests | `vcs pr list`. A draft with a hold comment, a PR whose merge needs a grant, and a PR the user must merge |
| The tracker | `vcs issue list --label blocked`, `--label needs-scoping`, and each `❓ Question:` comment with no answer (`vcs comment list <idx>`) |
| Harness refusals | A blocked `start_session`, a blocked issue write, or a denied permission. The refusal text is the item |
| The hand-off page and the memory | Open decisions that an earlier session wrote down |
| Hands, by pattern | A step that needs a browser login, such as a `vcs session login`. Also an admin token, a secret, a physical device, or a download |

## Phase 2: Cut the list

Kill an item when it fails one of these tests. Do the work for each kill. Do not ask.

| Kill it when | Instead |
|---|---|
| The agent can do it | Do it. [The working agreement](../../docs/Topics/VCS.md#setup-steps-run-the-safe-ones-yourself) says to run each safe setup step yourself. Only a step that needs the user's credentials or approval stays |
| The code or the tracker answers it | Read it, cite `file:line` or the issue, and move on |
| The user already answered | Use the answer. Never ask again. A popup that the user passed over stays passed over, unless its facts changed |
| A grant already covers it | Act under the grant. Quote the words |
| Both answers give the same work | It is not a decision. Pick the default and say so |

What stays must meet two tests. **(a)** Only the user can decide it or do it. **(b)** It blocks
or mis-aims real work. Rank by how much work it unblocks. A hands item that unblocks several
PRs goes first.

## Phase 3: Show the table

Print one table before you ask anything. Open with the counts: decisions, hands items, and PRs blocked. Name the date and the time.

| # | Kind | Need | Context | Blocks | Pick |
|---|---|---|---|---|---|
| 1 | Feedback | Merge #85 | Adds the test stage. CI green, base `main` | The test stage | Yes |
| 2 | Hands | Re-run CI job 7 in the browser | A runner ran out of disk | PR #96 | Steps below |

Name each PR and each issue with its title. A bare number makes the user look it up. The
**Context** cell says what the item is and the one fact that decides it. A reader with no memory
of the session must understand the row. When a cell is too small for that, add a short
paragraph under the table with the number of the row. Draw a picture instead of a table only
when the shape matters, such as a stack of PRs and what each blocks.

## Phase 4: Show what the user must see

Do this before the first popup. A popup covers the chat, and the user can not judge a thing
that the user has not seen.

| The item is about | Show |
|---|---|
| A layout, a screen, or a style | The screenshot or the swatch itself. Send it with `SendUserFile`, or draw it with the visual tool. Show before and after for a change |
| A design or a flow | The diagram, then each option beside it |
| A diff, a message, or a command to approve | The exact text, in a code block |
| A failed check | The first error line and the link to the run |
| A page on a server | An address that the user can reach. A user on Remote Control can not reach `127.0.0.1` or a local file |

Label each picture with the row number of its item. A link alone does not count when the picture
exists as a file. When you can not show a thing, say so in the row and give the reason. Never ask
for an approval of a thing that the user can not see.

## Phase 5: Ask the feedback items

Use `AskUserQuestion`, 1 to 4 questions a call, 2 to 4 options each. Follow the craft rules of
[`/ask-me-questions`](../ask-me-questions/SKILL.md#phase-3-draft-the-questions): the evidence
in the question text, one real consequence for each option, and your recommendation first with
`(Recommended)`.

**Post each question on its issue or PR first**, as a `❓ Question:` comment, then open the
popup. A popup reaches only a user at the screen. Read the answer from the popup, a reply, or
an `Answer:` line, and the newer one wins. After the answer, edit the comment to `✅ Answered:`.
See [the working agreement](../../docs/Topics/VCS.md#working-agreement-mode).

A grant is the user's own words in the room file. A merge grant, a junior grant, or a push
grant needs the exact words. Quote the user. Never write a grant for the user.

## Phase 6: Hand over the hands items

Give each hands item as a card. The user must do it with no more questions.

| Part | Content |
|---|---|
| **Why** | One sentence. Why the agent cannot do it |
| **Steps** | Numbered. Exact address, exact button, exact value. Each shell command in its own `bash` block, with no `$` prompt |
| **Done looks like** | What the user sees when it worked |
| **Check** | The read-only command that proves it, such as `vcs pr status 96` |
| **Cost** | About how long it takes |

**A secret never goes through chat.** Use the method of
[Secret-Capture.md](../../docs/Topics/Secret-Capture.md): the user types it into a file, and
the agent checks only that the value is not empty. Never ask the user to paste a secret.

After the cards, ask one `AskUserQuestion` per item, or one multi-select for the batch. The
options are `Done`, `Cannot do it`, and `Skip for now`. On `Done`, **run the check**. A claim of
done is not proof. If the check fails, say what you saw, and give the next step. On `Cannot do
it`, ask what blocks the user. Then make the card smaller, or find another route that stays
inside the rules.

## Phase 7: Write it back

Every answer lands on the tracker before the pass ends.

| Result | Where it goes |
|---|---|
| A decision on an issue or PR | Close its question comment. Add the date and "decided in `/unblock`" |
| A hold the user lifts | `vcs pr ready <n>` and a comment that says who lifted it |
| A `blocked` label that no longer holds | `vcs issue edit <idx> --rm-label blocked` |
| A hands step that finished | A short comment that names the check and its result |
| Work the answers opened up | A new issue with `vcs issue create` |

Write each body to a file in the scratchpad and send it with `--body-file`. Lint the prose with
the project's linter. Re-read each edited issue with `vcs issue view <idx>`, because an `ok`
does not prove that a label changed.

When the user is in a `/dev-session` room, tell the clearinghouse the answers as `ANSWER`
lines. Each line quotes the user and says what it covers. The user's answer covers only what
its words say.

## Output

1. **Done.** Each item, its answer or result, and its check. One line each.
2. **Unblocked.** Each PR, issue, or session that can now move.
3. **Still waiting.** Items the user skipped, with the one-line reason and what they block.
4. **Killed.** Items that you did yourself or that the code answered, with the evidence.

Do not recap the phases.
