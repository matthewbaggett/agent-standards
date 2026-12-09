# Design shown: Put the design in the chat

A session must show a design in the chat before it asks the user to approve the design. A link
to a pull request or a file is not the design. The user reads the chat. The user does not open
each link to find the design.

## The failure

A session writes a design document and opens a draft pull request. It then reports "the design
is in PR 125" and asks for approval. The user has never seen the design. The user must open the
PR, read it, and rebuild the choices. This happened more than once.

## Why the older rules did not stop it

| Rule | Why it missed |
|---|---|
| [Show, do not just tell](../../CLAUDE.md#show-do-not-just-tell-screenshots-playthroughs-diagrams) | It covers proof of a change and a diagram of structure. It names no design approval |
| [State the options in place](../../CLAUDE.md#say-what-the-choice-is-state-the-options-in-place) | It covers a pending decision in four named reports. A design approval is not one of the four |
| `check-draft-pr.sh` and `check-named-work.sh` | They test a draft PR and named open work. Neither reads for a missing design |
| Prose only | A rule that no check enforces fails under load |

## The rule

A turn that asks the user to approve, review, or sign off on a design shows the design in the
same turn. Show these parts:

- The structure, as a picture or a table. A short list of the key choices also works.
- Each open decision, with its options, its cost, and a recommendation.
- Then the ask. A link may follow, for the full detail.

## The hook

[`check-design-shown.sh`](../../hooks/check-design-shown.sh) is a Stop hook. It reads the last
assistant message.

| Test | Result |
|---|---|
| No line holds both a design word and an approval word | The hook passes |
| The turn called a picture tool (`show_widget` or `Artifact`) after the last user prompt | The hook passes |
| The message holds three or more list or table lines, or a fenced block of three or more lines | The hook passes |
| Anything else | The hook blocks the stop once |

The hook removes each link target and bare address before it counts lines. A list of links
adds no body. The stop that follows a block passes, so the hook can not loop.

The hook fails open on every fault. It can not tell a good design from a poor one. It tests only
that the message holds a body. The test table is
[`hooks/check-design-shown.test.sh`](../../hooks/check-design-shown.test.sh).

## Wiring

[`bin/install.sh`](../../bin/install.sh) links the hook into `.claude/hooks/`. A consuming
project registers it as a Stop hook next to `check-named-work.sh`. The
[`triage-loop.settings.json`](../../templates/triage-loop.settings.json) template holds the
entry.
