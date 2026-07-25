---
description: Run this project's pre-commit quality gate and check branch naming
allowed-tools: Bash(*), Bash(git status*)
---

Check that the current branch name is valid per `docs/Topics/VCS.md`
(`<type>/<short-description>`). If not, suggest something sensible and ask for confirmation
before renaming.

Then run this project's quality gate. The concrete checks — and how to invoke them (directly
on the host, or via `docker compose exec <service> ...`) — are documented in this project's
root `CLAUDE.md`, usually as a "Quality gate" table or a link to a `docs/Topics/Testing.md` /
`CI.md`. Read that and run every check it lists, in whatever execution context the project's
Environment section specifies (host shell vs. inside a container). Don't stop at the first
failure — run everything, so the user sees every problem at once; independent checks can
usually run in parallel.

At the end, give a short pass/fail summary per check. If anything failed, surface the
relevant output and stop there — do **not** commit or push (both require explicit permission
per `docs/Topics/VCS.md`).
