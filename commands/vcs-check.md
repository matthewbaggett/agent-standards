---
description: Run this project's pre-commit quality gate and check branch naming
allowed-tools: Bash(*), Bash(git status*)
---

Check that the current branch name is valid per the Version Control System (VCS) docs
(`docs/Topics/VCS.md`), in the form `<type>/<short-description>`. If not, suggest something
sensible. Ask for confirmation before you rename it.

Then run this project's quality gate. This project's root `CLAUDE.md` names the concrete
checks and how to run them: directly on the host, or through `docker compose exec
<service> ...`. It's usually a "Quality gate" table, or a link to `docs/Topics/Testing.md` or
`CI.md`. Read that doc. Run the checks it lists, in whatever context the project's Environment
section names (host shell, or inside a container). Don't stop at the first failure. Run
everything you decided to run, so the user sees every problem at once. Independent checks can
usually run in parallel.

**Scope the gate to the diff**, per
[VCS.md](docs/Topics/VCS.md#scope-the-gate-to-the-diff). Take `git diff --name-only
main...HEAD` plus anything uncommitted. Drop only the checks whose input files that list
doesn't touch. A lint's input is a known glob, so this is a fact, not a guess.

Two things this doesn't license. The coverage gate doesn't shrink to a subset of tests (100%
is a whole-suite property). A diff that mixes docs with any code, config, or workflow change
isn't docs-only.

At the end, give a short pass/fail summary per check. List what you skipped, and why, right
alongside it. A summary that omits the checks that never ran reads as a green gate when it
isn't one. If anything failed, surface the relevant output and stop there. Don't commit or push
(both require explicit permission per `docs/Topics/VCS.md`).
