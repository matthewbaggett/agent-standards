# Green claims: Check the facts behind a status report

An agent can end a turn with "PR 12 is green" and have no proof. The claim may rest on a run of
an older commit. The branch may have moved since. The PR may conflict with the new main. The
[`check-green-claims.sh`](../../hooks/check-green-claims.sh) Stop hook tests such a claim
with the live tracker and the git history before the report goes out. It checks facts, not
words. See issue [#303](https://git.grey.ooo/Grey.ooo/agent-standards/issues/303).

## What the hook checks

The hook reads the last assistant message. It tests each line that makes a claim.

| Claim in the line | The hook confirms it when |
|---|---|
| Main is green. The line names `main` and says green, and has no PR number | The newest CI run of `main` tests the live tip, and it ended in `success`. A sha in the line must match the tip |
| An open PR is green. The line has `#N` and says green | The CI state of the live PR head is `success`. A sha in the line must match the live head |
| An open PR is mergeable. The line has `#N` and says mergeable | `git merge-tree --write-tree` merges the live head into current main with no conflict |

Each claim it can't confirm prints one line that starts with `Unconfirmed:`. The hook blocks
the report while any such line remains. It blocks once. The stop that follows a block passes,
as in [`triage-loop-stop.sh`](../../hooks/triage-loop-stop.sh).

## When the hook says the checks are pending or red

The block names the tool: `watch-pr.sh <index>`
([`tools/forgejo/watch-pr.sh`](../../tools/forgejo/watch-pr.sh), linked as `bin/watch-pr.sh` in a
consuming project). Start it under `Monitor` and keep it running until it exits 0. It reads the live head
on each poll, so a push moves the watch with it. Then write the claim.

The desktop app's own rule says not to poll CI by hand, and its PR monitor reads a pull request
through `gh`. It can't bind a Forgejo pull request: it rejects the `/pulls/` address. So `bind_pr`
fails, and no monitor wakes the session. `watch-pr.sh` is the replacement, not a breach of that rule.
See the Version Control System (VCS) page, [VCS.md](VCS.md#watch-it-with-the-script).

## What counts as a claim

- A line that denies the claim is no claim. "Not green yet" and "has conflicts" pass.
- A `#N` that's not an open PR is no claim. The hook skips an issue number and a merged PR.
- The hook tests a line with a PR number for that PR. It tests a line with no PR number for main.

## What the hook can't see

- A claim in other words, such as "all checks passed."
- A PR named by title only.
- A report whose tracker read fails. The hook fails open on every fault, so a Stop hook never
  wedges a session.

## Deferred checks

The first version leaves out two of the five checks in the issue.

| Deferred check | Reason |
|---|---|
| A PR the report calls merged: read the live state from the tracker | It needs a parse of past-tense claims, and the false-positive rate isn't known yet |
| Two PRs merged within one CI run of each other: require a CI run on the final tip | It needs the merge time of each PR and the run times. The first version stays small |

## Wiring

Link the script into `.claude/hooks/` and add a second entry to the `Stop` list in
`.claude/settings.json`. This repo does both. A consuming project needs the same two steps.
The installer doesn't do them yet.

| Variable | Use | Default |
|---|---|---|
| `GREEN_CLAIMS_TOOLS` | The directory of the Forgejo scripts | `tools/forgejo` beside the hook |
| `GREEN_CLAIMS_REPO` | The checkout where the merge test runs | The current directory |
| `GREEN_CLAIMS_BASE` | The ref that stands for current main | `origin/main` |

The test table is [`hooks/check-green-claims.test.sh`](../../hooks/check-green-claims.test.sh).
