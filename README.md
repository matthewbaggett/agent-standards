# Grey.ooo agent-standards

Shared Claude Code working agreement for Grey.ooo's Symfony projects: answering style, the
git/VCS ground rules, and the slash commands that enforce them. Extracted from
`someones.computer` so every repo stays coherent instead of drifting copy-by-copy.

## What's in here

| Path | Purpose |
|---|---|
| `CLAUDE.md` | Portable "Answering style" + "Documentation style" sections — `@`-import this into a project's root `CLAUDE.md`. |
| `docs/Topics/VCS.md` | Full git/VCS working agreement (branching, commits, PRs, CI, WIP rules). `@`-import this from a project's own `docs/Topics/VCS.md` reference, or point straight at this copy. |
| `commands/audit-docs.md` | `/audit-docs` — checks docs against the codebase for drift. Fully generic. |
| `commands/vcs-check.md` | `/vcs-check` — runs the Symfony quality gate (`composer test:coverage`, `composer validate`, YAML/Twig lints) and checks branch naming. |
| `commands/ci-local.md` | `/ci-local` — reproduces `.github/workflows/ci.yml` locally via `act`. |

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

This assumes the Grey.ooo Symfony stack: Composer, `php bin/console`, PHPUnit/ParaTest with a
100% coverage gate, AssetMapper/Twig, `act`-reproducible GitHub Actions CI, and Forgejo
(`git.grey.ooo`) as canonical with `tea` for PR/issue management. A non-Symfony project can
still use `CLAUDE.md` and the VCS ground rules, but `vcs-check`/`ci-local` assume this stack.
