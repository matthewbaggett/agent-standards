# Tooling

How to reach for one-off CLI tools and utilities without polluting the host machine or the
project's own container stack.

## Prefer `docker run` over local installs

When a task needs a tool that isn't already available (a linter, a converter, a one-off
CLI utility), reach for `docker run <image> ...`. Skip `brew install`, `npm install -g`, and
`pip install` — and don't ask the user to install it themselves.

**Why:** installing tooling onto the host leaks into the user's machine setup, isn't
reproducible across contributors, and often needs cleanup that never happens. A `docker run`
invocation is self-contained, disposable, and leaves nothing behind.

```bash
docker run --rm -v "$PWD":/work -w /work <image> <command>
```

## Don't extend the project's `docker-compose.yml` for tooling

If the project already has a `docker-compose.yml`, it defines the project's actual runtime
stack — not a scratch space for ad hoc tools. Do not add a service to it just to get access
to a CLI tool for a single task. Use a standalone `docker run` instead, scoped to that one
invocation.
