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
