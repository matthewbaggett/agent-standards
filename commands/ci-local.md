---
description: Reproduce this project's CI/CD pipeline locally with act (Forgejo Actions semantics)
argument-hint: "[job]  the job/leg to run — see this project's CI workflow for names (default: the full gate)"
allowed-tools: Bash(act *), Bash(git status*)
---

Reproduce the CI/CD pipeline locally using `act`, which is installed on the host. The pipeline
is defined in `.github/workflows/*.yml`, but it actually **runs on Forgejo Actions at
`git.grey.ooo`**, not GitHub — GitHub only mirrors the result, so `gh run` / the GitHub Actions
tab are not a source of truth here (see `docs/Topics/VCS.md`). `act` runs the same workflow
file(s) locally with the same job/step definitions, so it's the closest thing to a guarantee a
push will pass before it happens.

**Treat this as a required step before pushing, not an optional extra.** A green local
test/lint run does not mean the pipeline itself is green — Docker builds, secret/credential
wiring, job ordering, and matrix legs only get exercised when the workflow actually runs.
Reach for `/ci-local` instead of a push-and-watch loop.

Before running, check:

- The job/matrix names in `.github/workflows/*.yml` (`act -l` lists them without running
  anything) — and read each job's `if:`/`needs:` to see what actually gates it. Do not infer
  a job is excluded just because the event you happen to be running doesn't trigger it. That's
  incidental to this run's event choice, not a rule the next invocation can rely on.
- Which jobs deploy, publish an image, or build more than one target architecture (a
  `--platform a,b` buildx invocation, a matrix keyed on architecture). A multi-architecture
  build is exactly as expensive under `act` as on the real runner — whichever architecture
  isn't the host's own is always emulated, never skipped — and it proves nothing beyond what
  CI already proves for real on every push. Treat it exactly like a deploy/publish job: skip
  it by default, and skip it for the *same reason* — not because some event/branch condition
  happens to gate it out this time.
- This project's `CLAUDE.md` or a `docs/Topics/CI.md`, if one exists, for anything already
  documented about running `act` here — heavy jobs (image builds needing a working Docker
  daemon), jobs gated to never run locally, or established argument conventions.

**Argument `$1` (optional):** a specific job or matrix leg to run. If empty, run every job
*except* the ones just identified as deploy, publish, or multi-architecture — name each one to
run explicitly with `-j` rather than invoking the event bare. A bare `act push` or
`act pull_request` runs the *entire* file. Whether it happens to skip the expensive jobs
depends on that job's own `if:`, which is a property of this workflow today, not a guarantee.
Naming the jobs you want is the only version of "the default gate" that's actually cheap and
actually excludes the right things regardless of how the workflow is wired.

```bash
act -l                                  # list jobs/legs without running anything
act push -j <job>                       # a single job, push event
act pull_request -j <job>               # pull_request event
act push -j <job1> -j <job2> -j <job3>  # the cheap/default set, named explicitly
act push --matrix <leg>                 # a single matrix leg, if the workflow uses a matrix
```

**Run `act` from the repo root, and don't override what a repo `.actrc` sets.** `act` reads
`~/.config/act/actrc`, then `~/.actrc`, then `./.actrc`, so a repo-local file is how a project
pins the flags its workflows actually need — invoke `act` from elsewhere and they silently
don't apply. The usual one is `--env-file`: act's default injects the repo's `.env` into every
job at a precedence *above* the workflow's own `env:`, which in a framework repo overrides
`APP_ENV`/`RAILS_ENV`/`NODE_ENV` and can fail an entire test job in a way the real runner never
would (the runner has no `.env` in its environment). If a local run fails at a scale or in a
manner that looks impossible on CI, suspect the local environment before the code, and check
the project's docs before reporting a regression.

Run it, then give a short pass/fail summary per job/leg. If a step fails, surface the relevant
output. Do **not** commit, push, modify files, or run a job that deploys/publishes — this is a
read-only check (and commits/pushes require explicit permission per `docs/Topics/VCS.md`).
