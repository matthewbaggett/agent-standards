---
description: Reproduce this project's CI/CD pipeline locally with act (Forgejo Actions semantics)
argument-hint: "[job]  the job/leg to run (see this project's CI workflow for names, default: the full gate)"
allowed-tools: Bash(act *), Bash(git status*)
---

Reproduce the CI/CD pipeline locally using `act`. The host already has `act` installed.
`.github/workflows/*.yml` defines the pipeline. It actually **runs on Forgejo Actions at
`git.grey.ooo`**, not GitHub. GitHub only mirrors the result. So `gh run` and the GitHub Actions
tab aren't a source of truth here (see `docs/Topics/VCS.md`). `act` runs the same workflow
files locally, with the same job, step, and matrix definitions. That makes it the closest thing
to a guarantee that a push will pass, before it happens.

**Treat this as a required step before pushing, not an optional extra.** A green local
test/lint run doesn't mean the pipeline itself is green. Docker builds, secret and credential
wiring, job ordering, and matrix legs only get exercised when the workflow actually runs.
Reach for `/ci-local` instead of a push-and-watch loop.

Before running, check:

- The job and matrix names in `.github/workflows/*.yml`. `act -l` lists them without running
  anything. Read each job's `if:` and `needs:` to see what actually gates it. Don't exclude a
  job just because the event you happen to be running doesn't trigger it. That's incidental to
  this run's event choice, not a rule the next invocation can rely on.
- Which jobs deploy, publish an image, or build for more than one CPU type (a `--platform a,b`
  buildx step, or a matrix keyed on CPU type). This costs the same under `act` as on the real
  runner. Any CPU type that isn't the host's own is always emulated, never skipped. It proves
  nothing beyond what CI already proves, for real, on every push. Treat it like a deploy or
  publish job: skip it by default. Skip it for the *same reason* each time, not because some
  event or branch rule happens to gate it out this time.
- This project's `CLAUDE.md`, or a `docs/Topics/CI.md` if one exists. Look there for anything
  already written down about running `act` here: heavy jobs (image builds that need a working
  Docker daemon), jobs that must never run locally, or agreed argument conventions.

**Argument `$1` (optional):** a specific job or matrix leg to run. If empty, run every job
*except* the ones just identified as deploy, publish, or multi-architecture. Name each one to
run explicitly with `-j` rather than invoking the event bare. A bare `act push` or
`act pull_request` runs the *entire* file. Whether it happens to skip the expensive jobs
depends on that job's own `if:`. That's a property of this workflow today, not a guarantee.
Naming the jobs you want is the only version of "the default gate" that's actually cheap. It's
also the only version that excludes the right things no matter how the workflow gets wired.

```bash
act -l                                  # list jobs/legs without running anything
act push -j <job>                       # a single job, push event
act pull_request -j <job>               # pull_request event
act push -j <job1> -j <job2> -j <job3>  # the cheap/default set, named explicitly
act push --matrix <leg>                 # a single matrix leg, if the workflow uses a matrix
```

**Run `act` from the repo root. Don't override what a repo `.actrc` sets.** `act` reads
`~/.config/act/actrc`, then `~/.actrc`, then `./.actrc`. A repo-local file is how a project
locks in the flags its workflows need. Run `act` from elsewhere, and those flags just don't
apply, with no warning. The usual one is `--env-file`. By default, act loads the repo's `.env`
into every job, and ranks it *above* the workflow's own `env:`. In a framework repo, this can
override `APP_ENV`, `RAILS_ENV`, or `NODE_ENV`. That can fail a whole test job in a way the real
runner never would. The runner has no `.env` file in its environment. If a local run fails at a
scale, or in a way, that looks impossible on CI, suspect the local setup before the code. Check
the project's docs before you report a bug.

Run it, then give a short pass/fail summary per job or leg. If a step fails, surface the
relevant output. Don't commit, push, modify files, or run a job that deploys or publishes. This
is a read-only check. Commits and pushes need explicit permission per `docs/Topics/VCS.md`.
