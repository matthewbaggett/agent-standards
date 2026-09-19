---
description: Run this project's pre-commit quality gate and check branch naming
allowed-tools: Bash(*), Bash(git status*)
---

Check that the current branch name is valid per `docs/Topics/VCS.md`
(`<type>/<short-description>`). If not, suggest something sensible and ask for confirmation
before renaming.

Then run this project's quality gate. Find the concrete checks in this project's root
`CLAUDE.md`, as a "Quality gate" table or a link to a `docs/Topics/Testing.md` / `CI.md`. That
also says how to invoke them — directly on the host, or via `docker compose exec <service>
...`. Read it and run every check it lists, in whatever execution context the project's
Environment section specifies (host shell vs. inside a container). Don't stop at the first
failure — run everything, so the user sees every problem at once; run independent checks in
parallel.

If `scripts/lint-prose.sh` exists in this project, also run it against any changed Markdown
docs and the drafted commit message (`scripts/lint-prose.sh --stdin`) — see
`docs/Topics/Language-Complexity.md`. Skip this step if the script isn't present — it's opt-in
per project, not mandatory everywhere.

At the end, give a short pass/fail summary per check. If anything failed, surface the
relevant output and stop there — do **not** commit or push (both require explicit permission
per `docs/Topics/VCS.md`).
