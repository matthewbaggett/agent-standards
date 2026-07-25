---
description: Run the pre-commit quality gate (tests + 100% coverage, composer validate, YAML/Twig lints)
allowed-tools: Bash(composer *), Bash(php bin/console *), Bash(git status*)
---

Check that the current branch name is valid per `docs/Topics/VCS.md`
(`<type>/<short-description>`). If not, suggest something sensible and ask for confirmation
before renaming.

Then run the repo's pre-commit quality gate as documented in `docs/Topics/VCS.md`. All must
pass before a commit is allowed. Run each and report the result of each — these can run in
parallel:

1. **Tests + 100% coverage gate:**
   ```bash
   composer test:coverage
   ```
2. **composer.json is well-formed:**
   ```bash
   composer validate --strict --no-check-publish
   ```
3. **YAML config lints:**
   ```bash
   php bin/console lint:yaml config --parse-tags
   ```
4. **Twig template lints:**
   ```bash
   php bin/console lint:twig templates
   ```

Do not stop at the first failure — run all four so the user sees every problem at once.

At the end, give a short pass/fail summary per check. If anything failed, surface the
relevant output and stop there — do **not** commit or push (both require explicit permission
per `docs/Topics/VCS.md`).
