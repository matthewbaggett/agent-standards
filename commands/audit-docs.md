---
description: Comb the docs and verify every concrete claim is still grounded in the codebase
argument-hint: "[path]  optional: a single doc file to audit instead of all"
---

Audit the project documentation for **drift** — claims that were true when written but no
longer match the codebase. Our docs are deliberately specific: exact file paths, class and
namespace names, env vars, config keys and values, route prefixes, PSR-4 mappings. That
specificity makes them verifiable — and makes stale ones actively misleading. Your job is to
check the concrete, falsifiable claims against reality and report what no longer holds.

## Scope

Audit these unless `$1` names a single file (then audit only that):

- `CLAUDE.md` (root)
- `docs/Topics/*.md`
- `docs/*.md` and `docs/**/*.md`

Read each fully before judging it — a claim may be qualified or scoped elsewhere in the same
file.

## What counts as a verifiable claim (check these)

Go through each doc, extract claims of these kinds, and verify each against the actual repo.
Cite `doc:line` for the claim and the `file:line` source of truth you checked it against.

| Claim type | How to verify |
|---|---|
| **File / directory paths** (`src/...`, `config/...`, a named class file) | The path exists (Read / `ls`). |
| **Class / namespace / interface names** (`App\...`) | `grep -rn` finds the declaration where the doc implies it lives. |
| **PSR-4 mappings** | Match against `composer.json` `autoload` / `autoload-dev`. |
| **Env var names** (`DATABASE_URL`, `OAUTH_*`, `MAILER_DSN`, ...) | `grep` in `.env`, `.env.*`, `compose*.yaml`, and the code that reads them. |
| **Config keys / values** (mcp, api_platform, security, twig) | Read the referenced `config/**/*.yaml` and confirm the key/value. |
| **Routes & prefixes** (routes.yaml, ApiPlatform `uriTemplate`) | Read `config/routes.yaml`, `config/routes/*.yaml`, and the controllers/attributes. |
| **Commands** (`composer test:coverage`, `php bin/console ...`, `./deploy.sh`, `act ...`) | The script/console command exists (`composer.json` scripts, `bin/console`); flags match. |
| **Docker / compose** (service `app`, port `7500`, image tags) | Read `compose.yaml`, `compose.*.yaml`, `Dockerfile`. |
| **CI pipeline** (`build` → `validate` → `lint yaml/twig` → `test:coverage` → `push` → `deploy`) | Match `.github/workflows/ci.yml`. |
| **Cross-doc links** (`[...](...)`, anchors) | The target file/anchor exists. |
| **Entity / endpoint tables** | Spot-check entity classes exist under `src/Entity/` and endpoints exist as controllers or ApiPlatform operations. |

Do **not** try to verify soft claims (rationale, history, "why we did X", intent, external
dev-host state you can't reach). Note them as *unverifiable* rather than flagging them.

## Method

1. Build the file list (respect `$1`).
2. For each doc, extract the concrete claims above.
3. Verify each with the cheapest reliable tool — prefer `grep`/Read over booting anything.
   Batch independent `grep`/`ls` calls.
4. Classify every checked claim as:
   - ✅ **grounded** — matches reality,
   - ⚠️ **drifted** — contradicts reality (give the actual current value),
   - ❓ **unverifiable** — can't be checked from this repo (say why).

## Output

Lead with a summary table: per doc, counts of grounded / drifted / unverifiable. Then, for
every **drifted** claim only, a section with:

- `doc:line` and the quoted claim,
- what reality actually is now (with the `file:line` you checked),
- a concrete suggested edit.

List unverifiable claims briefly at the end so the user knows what wasn't covered. Do **not**
edit any docs in this pass — report first. If the user then asks, apply the fixes on a `docs/`
branch (commits require explicit permission per `docs/Topics/VCS.md`).
