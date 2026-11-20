---
name: dev-land-it
description: Draw a roadmap of the steps that still stand between the topics of this thread and landed. Read the live state first, then draw a diagram of each topic, each step, each blocker, and who owns the next move. Run it when the user asks how to land the work, or at a hand-off.
argument-hint: "(no arguments. It reads the current thread, and the live state of each PR and issue the thread names)"
allowed-tools: Bash(git *), Bash(bin/vcs-pr-status.sh *), Bash(bin/vcs-ci-runs.sh *), Bash(bin/vcs-issue-view.sh *), Read, mcp__ccd_session_mgmt__list_sessions, mcp__visualize__read_me, mcp__visualize__show_widget
---

This skill draws one picture: what stands between this thread and landed. It reads state and never writes. It reports, and it never merges,
pushes, or changes a pull request.

## 1. Find the topics

List each topic that the thread opened and left open. A topic is one of these:

- A pull request, an issue, or a branch that the thread names.
- A follow-up that the thread filed or promised.
- A decision that waits on the user.

Skip a topic that has merged or closed, and say so in one line below the picture.

## 2. Read the live state

Never draw from memory. For each topic, read the state now:

| Topic | Read it with |
|---|---|
| A pull request | `bin/vcs-pr-status.sh <n>`. Add `--repo owner/name` for another repo. Columns: state, draft, mergeable, conflicts, CI word, head sha |
| The CI runs of a head | `bin/vcs-ci-runs.sh`, then pick the rows with the head sha |
| An issue | `bin/vcs-issue-view.sh <n>` |
| A local branch | `git status`, `git log origin/<branch>..HEAD` |

CI that says `pending` is pending. Never draw it green. A draft pull request isn't ready.

## 2b. Find who is on each pending step

For each orange step, and each topic with no orange or gold step, find the session that works
it. Read two sources:

| Source | What it tells you |
|---|---|
| `mcp__ccd_session_mgmt__list_sessions` with `{"linked": true}` | Each linked session, its title, and its state: working, idle, or needs the user |
| The `⏳in-progress` label and the claim comment on the PR or issue (`bin/vcs-issue-view.sh <n>`) | The session that claimed the index, and its host and session id |

Match a session to a step by the PR or issue number in its title or branch. A session in the
`working` state on the step is **on it**. An `idle` session, a session of another topic, or no match means
**nobody is on it**. The current session counts as on it when it watches the step.

## 3. Find the steps and the blockers

For each topic, list the steps in order, from now to landed. Mark each step with one state:

| State | Draw it as |
|---|---|
| Done | A teal box |
| The user can resolve it right now | A **gold** box: amber fill, a 2px gold border, and the word "Now" in its subtitle. Draw this one last, so it stands out |
| Pending: it waits on an event that has started, such as a CI run, and it goes gold when that event ends | An **orange** box (`c-coral`), with the event named in its subtitle. This covers the pending check, and the step that the check gates |
| Waits on a step that hasn't started | A gray box, with the blocking step named in its subtitle |
| Blocked by another step | An arrow from the step that blocks it |

**Gold means high and dry: nothing stands in the step's way, and only the user can move it.**
Test each step for it: every earlier step it
needs has finished, and only a decision, a go-ahead, or a user-only action remains. Examples are a
merge whose CI is green, a question that waits for an answer, and a permission the classifier
denied. A step that waits on a running CI check is orange, and a step that waits on a step not yet
started is gray. Neither is gold, even when the user must act later. Gold is the one highlight
that says act now. Orange says soon. Put the gold steps first in the reply, as a
short list with the exact question or action for each.

Mark who owns the next move: the session, the user, CI, or another repo.

## 4. Draw it

Load the visual tool with `mcp__visualize__read_me` (module `diagram`). Then call
`mcp__visualize__show_widget` with one SVG.

Keep it plain:

- Use straight rectangles and straight arrows. Add no filter, no wobble, and no custom font.
- Use the tool's colour classes, so the picture reads in light and dark. Draw a gold step as a
  `c-amber` rect with `stroke="#D4A017"` and `stroke-width="2"`.
- Put one swim lane for each topic. Put the steps left to right. End each lane at one box:
  `landed`.
- Under each orange box, add one small tag. When a session is on it, write its short name and
  working. When nobody is on it, write no session in the amber ramp's dark text, and draw a
  dashed outline round the box. That outline is the prompt to start a session for it.
- Open with the counts: the count of steps that finished, the count that wait, and the count that a step blocks.
- Name the date and time of the state in a corner.

The picture holds the shape. Keep the words in it short. Put the sentences in the reply.

## 5. Reply

After the picture, write at most five short lines:

1. Each gold step, with the exact yes or no question or action for it. Put these first. When
   no step is gold, say so in one line, and name the orange steps that go gold next.
2. Each orange step with no session on it, with the one line that starts it, for example
   "No session on PR 504 CI. Start one to read the red job and fix it?"
3. The one other step that unblocks the most.
4. Each step that waits on CI, with the run address.
5. Any topic that you skipped, and why.
6. A last line that asks if the session should take the next step.

## What this skill never does

- It never replaces the status table. `/status-of-the-room` does that for a dev session room.
- It never acts. A merge, a push, and a pin bump stay with the user's own go-ahead.
