# Screenshot gate: A visual change arrives with a picture

A pull request that changes a user interface (UI) shows a screenshot or a swatch. The
continuous integration (CI) gate on this page fails one that does not. A draft fails too.

## Add it to a repository

1. Copy [templates/workflows/ui-screenshots.yml](../../templates/workflows/ui-screenshots.yml)
   to `.forgejo/workflows/ui-screenshots.yml`.
2. Copy [templates/ui-paths](../../templates/ui-paths) to `.ui-paths` and keep the lines that
   fit the project.

The workflow checks out `agent-standards` itself, so it needs no submodule and no secret. A
repository with no `.ui-paths` fails, so a copied workflow cannot pass by naming nothing.

## Declare the interface files

`.ui-paths` holds one extended regular expression per line. Each one matches a path
from the repository root.

| Line | Meaning |
|---|---|
| `^cmd/` | Each file under `cmd/` is UI |
| `\.css$` | Each style sheet is UI |
| `!_test\.go$` | A Go test is not UI, even under `cmd/` |
| `# text` | A comment |

The gate reads the file from the base branch and from the head branch. A file counts when
either version names it. A pull request thus cannot narrow the list to hide its own change.
A narrower list takes effect after the merge.

## Show the change

Put one of these in the description. A draft needs it from its first push.

| Proof | Form |
|---|---|
| A committed picture or video | A commit-pinned link: `.../raw/commit/<sha>/<path>.png` |
| A committed swatch page | A commit-pinned link to an HTML file with `swatch` in its path |
| An attached picture | `vcs attach <number> <file>`, or the upload box of the forge |

A branch link does not count, because it breaks when the branch goes. A link inside an HTML
comment or a code block does not count, because the reviewer cannot see it. For the form of a
before and after pair, see [Before-After-Screenshots.md](Before-After-Screenshots.md).

Code that is not written yet has no screenshot. Show its [swatch](Swatches.md) instead.

A comment from `vcs attach` does not start the workflow again. Edit the description or push,
and the next run counts the attached file.

## Mark a change that a user cannot see

A rename or a refactor can touch a UI file and change nothing on screen. Add this line to the
description, with the reason:

```text
No visual change: renames an internal type, no widget or string changes
```

The reason has three words or more, on the same line. It is part of the description, so the
reviewer reads it and judges it. The gate also prints it in its log. The old label
`no-visual-change` does not pass on its own.

## When the check runs

The workflow runs when a pull request opens, gets a push, or gets an edit of its description.
It runs for a draft. The gate reads the live pull request, so a re-run sees the latest text.

A red check stops a merge only where branch protection requires it. An administrator sets
that. See the Version Control System (VCS) page, [VCS.md](VCS.md#pull-requests).

## Limits

- The gate counts that proof is present. It cannot judge that the picture shows this change.
- An old picture on the pull request still counts after a new UI push.
- A UI file that `.ui-paths` does not name passes unseen.

## Related

The check is `scripts/check-pr-screenshots.sh`, and `scripts/pr-ui-gate.sh` reads the pull
request for it. `vcs check screenshots` is a smaller form of the same check. It knows no
`.ui-paths`, no reason line, and no comment attachment.

Test both with `scripts/check-pr-screenshots.test.sh` and `scripts/pr-ui-gate.test.sh`.
