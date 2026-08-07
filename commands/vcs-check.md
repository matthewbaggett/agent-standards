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
`CI.md`. Read that and run the checks it lists, in whatever execution context the project's
Environment section specifies (host shell vs. inside a container). Don't stop at the first
failure — run everything you decided to run, so the user sees every problem at once;
independent checks can usually run in parallel.

**Scope the gate to the diff** per
[VCS.md](docs/Topics/VCS.md#scope-the-gate-to-the-diff). Take
`git diff --name-only main...HEAD` plus anything uncommitted, and drop only the checks whose
input files that list does not touch — a lint's input is a known glob, so this is decidable
rather than a guess. Two things it does not license: the coverage gate does not reduce to a
subset of tests (100% is a whole-suite property), and a diff that mixes docs with any code,
config or workflow change is not docs-only.

At the end, give a short pass/fail summary per check, **listing what you skipped and why**
alongside it — a summary that silently omits the checks that never ran reads as a green gate
when it isn't one. If anything failed, surface the relevant output and stop there — do
**not** commit or push (both require explicit permission per `docs/Topics/VCS.md`).
