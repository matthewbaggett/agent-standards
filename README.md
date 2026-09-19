# Grey.ooo agent-standards

Shared Claude Code working agreement for Grey.ooo projects: answering style, git/VCS ground
rules, and the slash commands that enforce them — plus optional, layered language- and
framework-specific conventions. Extracted from `someones.computer`, Printshop, and Interchange
so every repo stays coherent instead of drifting copy-by-copy.

## Layering

Three layers, each independently importable — a project only pulls in what applies to it:

| Layer | Path | Applies to |
|---|---|---|
| Universal | `CLAUDE.md`, `docs/Topics/*.md`, `commands/*.md` | Every project, any language |
| Language | `languages/<lang>/CLAUDE.md` (+ topic docs) | Every project in that language |
| Framework | `frameworks/<name>/CLAUDE.md` (+ topic docs) | Every project on that framework |

Only `languages/php/` and `frameworks/symfony/` exist today, since that's what's been audited
so far. Add a new layer the same way: a `CLAUDE.md` entry point, with only facts confirmed
across **two or more repos**. A single project's quirk belongs in that project's own
`docs/Topics/`, not here — see
[Documentation-Conventions.md](docs/Topics/Documentation-Conventions.md).

## What's in here

| Path | Purpose |
|---|---|
| `CLAUDE.md` | Portable "Answering style" / "Documentation style" sections, a Forgejo-not-GitHub callout, a tooling callout, and the "seeing changes through" habits (watch CI to green, run the app). `@`-import into a project's root `CLAUDE.md`. |
| `docs/Topics/VCS.md` | Full git/VCS working agreement (branching, commits, PRs, CI, WIP rules). `@`-import from a project's own `docs/Topics/VCS.md` reference, or point straight at this copy. |
| `docs/Topics/Documentation-Conventions.md` | The `docs/Topics/` + `Errata.md` + `Plans/` + `Issues/` documentation structure. **Optional** — only adopt if the project actually organises docs this way. |
| `docs/Topics/Tooling.md` | Prefer `docker run` for one-off tooling over local installs; never extend a project's own `docker-compose.yml` just to get a tool. `@`-import from a project's own `docs/Topics/Tooling.md` reference, or point straight at this copy. |
| `docs/Topics/Language-Complexity.md` | The Vale + alex prose-linting stack (jargon, passive voice, weasel words, sentence length, readability grade, insensitive language) — `scripts/lint-prose.sh` plus a reusable CI workflow. |
| `commands/audit-docs.md` | `/audit-docs` — checks docs against the codebase for drift. Fully generic. |
| `commands/vcs-check.md` | `/vcs-check` — checks branch naming, then runs whatever quality gate the *consuming project's own* `CLAUDE.md` documents. Generic by design — see [Requirements on the consuming project](#requirements-on-the-consuming-project). |
| `commands/ci-local.md` | `/ci-local` — reproduces the project's CI/CD pipeline locally via `act` (Forgejo Actions semantics, not GitHub's). Generic by design, same needs. |
| `languages/php/CLAUDE.md` | PHP-specific gotchas — currently just the shared `matthewbaggett/php*` base image's prod-tuned opcache footgun, confirmed independently in all three source repos. |
| `frameworks/symfony/CLAUDE.md` | Symfony/API Platform-specific gotchas — currently just the `routes.yaml` prefix vs. `uriTemplate` behaviour. |

### Requirements on the consuming project

`vcs-check` and `ci-local` don't hardcode tool invocations — projects differ (host `composer`
vs. `docker compose exec <service> ...`; PHPUnit-only vs. PHPUnit+PHPStan+php-cs-fixer). Instead
they read the consuming project's own root `CLAUDE.md` for a "Quality gate" table, or a
matching link to `docs/Topics/Testing.md`/`CI.md`. That table names the concrete checks and
how to run them — keep it accurate locally, since these commands rely on it.

## Consuming this in a project

Add as a submodule, conventionally at `.claude/agent-standards`:

```bash
git submodule add https://git.grey.ooo/Grey.ooo/agent-standards.git .claude/agent-standards
```

**Root `CLAUDE.md`:** replace the project's own "Answering style" / "Documentation style"
prose with an import line, and keep project-specific tables (stack, paths, quality-gate
commands) local:

```markdown
@.claude/agent-standards/CLAUDE.md
```

**VCS doc:** point the project's VCS import straight at the shared copy instead of keeping a
local `docs/Topics/VCS.md`:

```markdown
@.claude/agent-standards/docs/Topics/VCS.md
```

**Tooling doc:** same pattern — `CLAUDE.md`'s tooling callout links to `docs/Topics/Tooling.md`
by relative path, so a consuming project needs that path to resolve too:

```markdown
@.claude/agent-standards/docs/Topics/Tooling.md
```

**Language/framework layers (optional):** import only the ones that apply, alongside the
universal `CLAUDE.md` import:

```markdown
@.claude/agent-standards/languages/php/CLAUDE.md
@.claude/agent-standards/frameworks/symfony/CLAUDE.md
```

**Slash commands:** symlink each one into `.claude/commands/` so Claude Code picks it up:

```bash
cd .claude/commands
ln -s ../agent-standards/commands/audit-docs.md audit-docs.md
ln -s ../agent-standards/commands/vcs-check.md vcs-check.md
ln -s ../agent-standards/commands/ci-local.md ci-local.md
```

## Updating

Pull changes into a consuming project like any submodule bump:

```bash
git -C .claude/agent-standards pull origin main
git add .claude/agent-standards
git commit -m "Bump agent-standards"
```

## Scope

The universal layer assumes only: git + Forgejo (`git.grey.ooo`, canonical) with `tea`,
`act`-reproducible CI defined under `.github/workflows/`, and Docker available on the host for
one-off tooling (see `docs/Topics/Tooling.md`). That's true for any Grey.ooo repo regardless of
language. Anything more specific — Composer, `php bin/console`, PHPUnit/coverage gates,
AssetMapper/Twig — belongs in the `languages/`/`frameworks/` layers above, imported only where
it applies.
