---
description: Reproduce the GitHub/Forgejo CI pipeline locally with act
argument-hint: "[job]  e.g. build | deploy (default: build)"
allowed-tools: Bash(act *), Bash(git status*)
---

Reproduce the CI pipeline (`.github/workflows/ci.yml`) locally using `act`, which is installed
on the host. This runs the **real** workflow: it builds the production image, runs
`composer validate --strict`, lints YAML config and Twig, then runs `composer test:coverage`
(ParaTest + 100% coverage gate).

**Heads-up:** the `build` job builds the full production Docker image (buildx, and the
`grey-ooo/brand-kit` fetch needs `COMPOSER_AUTH` for `git.grey.ooo`). It is heavy and needs a
working Docker daemon. The `deploy` job SSHes to the dev host and is guarded to never run from
github.com — do not attempt it locally.

**Argument `$1` (optional):** the job to run. Default to `build` (the gate). Only run `deploy`
if the user explicitly asks.

- No argument → run the build/test gate:
  ```bash
  act push -j build
  ```
- Pull-request event instead of push (skips the image push/deploy steps):
  ```bash
  act pull_request -j build
  ```

Run it, then give a short pass/fail summary. If a step fails, surface the relevant output. Do
**not** commit, push, or modify files — this is a read-only check (and commits require explicit
permission per `docs/Topics/VCS.md`).
