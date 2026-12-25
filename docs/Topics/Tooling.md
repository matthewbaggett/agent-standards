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
| `ghcr.io/matthewbaggett/act-runner:php8.5-tools` | `VALE_VERSION` and its checksums, in the `Dockerfile` of `Grey.ooo/actions-runner` |
| A consuming project's `mise.toml` and `mise.lock` | The `vale` entry |

This repo's workflows install no Vale. Each job that runs Vale runs in the `php8.5-tools`
image, so the image pin is the CI pin. Change each pin to the same release. Change the version
and the hash together. Get the hash from the release's `vale_<version>_checksums.txt` file.

## Workflow jobs: Use the `php8.5-tools` image

A CI job that needs PHP, Vale, alex, Node, ShellCheck, actionlint, or Go runs in
`ghcr.io/matthewbaggett/act-runner:php8.5-tools`. The job doesn't install these tools. See the
README of `Grey.ooo/actions-runner` for each tool and its version.

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    container: ghcr.io/matthewbaggett/act-runner:php8.5-tools
    env:
      ALEX_ROOT: /opt/alex
```

| Don't add | Why |
|---|---|
| `apt-get install php-cli`, or `shivammathur/setup-php` | The image has PHP 8.5 |
| A Vale download | The image pins Vale |
| `actions/setup-node`, or `npm --prefix tools/alex ci` | The image has Node, and alex is at `/opt/alex`. Set `ALEX_ROOT=/opt/alex`. The image doesn't set it |
| `actions/setup-go` | The image has Go 1.27.1 |
| A ShellCheck or actionlint download | The image has both |

A job that runs `lint-prose-quality.php` or `lint-prose.sh` sets `ALEX_ROOT=/opt/alex`.
`tools/alex/run-alex.test.sh` fails when such a job lacks the image or the variable. The
`vcs-guard` job is the one exception. Its test needs perl, which the image lacks, so it runs on
the host and its prose rows skip alex.

## Local alex: Run it from the image

`tools/alex/run-alex.sh` runs alex for both `lint-prose-quality.php` and `lint-prose.sh`. It
takes the checker from `lexi` first. lexi is the static Go port of alex
([Grey.ooo/lexi](https://git.grey.ooo/Grey.ooo/lexi)). The script uses `vcs lexi`, else `lexi` on
`PATH`, and calls it with `--reporter=json`. `LEXI_BIN` names one binary instead. Without lexi,
it takes alex from `ALEX_ROOT`, then from `tools/alex/node_modules`, then from the
`php8.5-tools` image with `docker run`. A local run
needs no `npm` install on the host. The first run pulls the image. Set `ALEX_IMAGE` to use
another image. With none of these, the lint skips the check, and it prints a note.

`ALEX_ENGINE` picks the engine:

| Value | Effect |
|---|---|
| `auto` (default) | lexi if found, else alex |
| `alex` | Skip lexi. Use the alex routes only |
| `lexi` | Use lexi only. Exit 3 when lexi is missing. Never fall back to alex |

Both engines keep the same contract. Exit 0 or 1 means the check ran. The report is JSON on
STDERR. Exit 3 means no engine is available.

A new Vale release can find more with the same styles. Before you move a pin, run the old and
the new version over a few consumers' docs and a few recent issue bodies. Read the new matches.
Fix the real ones. Change a rule only when its new matches are false positives, and write the
reason in the rule file. Issue #110 did this for the move to 3.22.0.
