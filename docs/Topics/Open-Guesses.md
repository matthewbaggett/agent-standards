# Open guesses: Settle each guess before a turn ends

A session can state a guess, or say that it did not check a fact, and then go on. The user can
read that guess as a fact. The [`check-open-guesses.sh`](../../hooks/check-open-guesses.sh) Stop
hook holds the stop once and names each open guess. See issue
[#761](https://git.grey.ooo/Grey.ooo/agent-standards/issues/761).

## What the hook reads

The hook reads the assistant messages of the transcript, not only the last one. It starts after
its own last block, and it reads at most 40 messages. So it names each guess one time only. It
keeps no state file, and it calls no model. It reads the last 3 MB of the transcript.

## What counts as a guess

| Kind | Phrases |
|---|---|
| A guessed cause or fact | `probably`, `likely`, `presumably`, `I think`, `I suspect`, `I believe`, `I assume`, `assumed`, `my guess`, `not sure`, `unsure`, `unclear why`, `may be why`, `could be the`, `suggests that`, `seems to`, `appears to`, `should fix`, `should work` |
| An unchecked fact | `unconfirmed`, `unverified`, `untested`, `unchecked`, `not yet verified`, `not measured`, `I did not check`, `I have not confirmed` |

The hook also reads the short forms with an apostrophe, such as the short form of `did not`.

## What does not count

| The sentence | Why it passes |
|---|---|
| Says why the session can not check, with `because`, `without`, `since` or `until` | This is the third answer that the hook asks for |
| Is a question | It claims no fact |
| Is about the user, such as `you have not checked` | The session does not own it |
| Leaves a decision to the user, such as `your call` | The user owns it |
| Is in a fenced block, a quoted line, a code span or quote marks | It is not the voice of the session |
| Reports state only, such as `CI has not finished` or `I have not merged it` | It is a fact |

## What settles a guess

A later sentence settles a guess when it meets both conditions.

1. It confirms or rules out. Phrases: `confirmed`, `verified`, `ruled out`, `I checked`,
   `turned out`, `measured`, `reproduced`, `was wrong`, `the cause was`, `tests pass`. A
   sentence that says why the session can not check also counts.
2. It shares two content words with the guess.

So a bare `Confirmed.` settles nothing. Name the thing again.

## Examples

| Text in the transcript | Result |
|---|---|
| `The runner was probably out of memory.` | Held |
| `I have not measured three at once.` | Held |
| `The holding force of 6 N is assumed.` | Held |
| `CI has not finished. I have not merged it.` | Passes |
| `Is it probably the cache?` | Passes |
| `The crash is probably a stale lock file.` then `Confirmed: a stale lock file caused the crash.` | Passes |
| `The runner was probably out of memory.` then `Confirmed: the branch name passes the lint.` | Held |

## Limits

- The match is on words. It can miss a guess that uses none of them.
- It can hold a guess that a later message settled in other words. The session then says so in
  one line, and the turn ends.
- A first block in a long session can name guesses from hours ago. It names six at most.

## Who the hook skips

A subagent passes. A coordinator session with `AGENT_STANDARDS_COORDINATOR=1` passes. The stop
that follows a block passes, so the hook can not loop. Each fault passes, such as a missing
`jq` or a transcript that the hook can not read.

[`check-named-work.sh`](../../hooks/check-named-work.sh) differs: it reads the last message only,
for work that a session still has to do. When both hooks block the same stop, the session answers both in
one turn. A consuming project gets this hook from `bin/install.sh`. The table of cases is in
[`check-open-guesses.test.sh`](../../hooks/check-open-guesses.test.sh).
