# Tooling

How to use one-off CLI tools without harming the host machine or the project's own container
stack.

## Prefer `docker run` over local installs

A task can need a tool that isn't already there: a linter, a converter, a one-off CLI utility.
Reach for `docker run <image> ...` instead. Don't use `brew install`, `npm install -g`, or
`pip install`. Don't ask the user to install it either.

**Why:** installing a tool onto the host leaks into the user's machine setup. It isn't
reproducible across contributors. It often needs cleanup that never happens. A `docker run`
command is self-contained. It's disposable. It leaves nothing behind.

```bash
docker run --rm -v "$PWD":/work -w /work <image> <command>
```

## Don't extend the project's `docker-compose.yml` for tooling

A project's `docker-compose.yml`, if it has one, defines the real runtime stack. It isn't a
scratch space for ad hoc tools. Don't add a service to it just to reach a CLI tool for a single
task. Use a standalone `docker run` instead. Scope it to that one task.

## Vale: Follow the latest release

grey.ooo uses the latest [Vale](https://vale.sh) release. Today that's 3.22.0. The project
lives at `github.com/vale-cli/vale`. The old `errata-ai/vale` address redirects there. Use the
new one.

These places pin Vale's version:

| Where | What to change |
|---|---|
| `.github/workflows/lint-tracker-prose.yml`, "Install Vale" step | `VALE_VERSION` and `VALE_SHA256` |
| `.github/workflows/lint-prose.yml`, `workflow_call` inputs | The `vale-version` and `vale-sha256` defaults |
| `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | The image's own pin, in `Grey.ooo/actions-runner` |
| A consuming project's `mise.toml` and `mise.lock` | The `vale` entry |

Change each pin to the same release. Change the version and the hash together. Get the hash
from the release's `vale_<version>_checksums.txt` file. The workflows check it with
`sha256sum -c`, so a wrong hash stops the job.

A new Vale release can find more with the same styles. Before you move a pin, run the old and
the new version over a few consumers' docs and a few recent issue bodies. Read the new matches.
Fix the real ones. Change a rule only when its new matches are false positives, and write the
reason in the rule file. Issue #110 did this for the move to 3.22.0.
