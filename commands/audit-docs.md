---
description: Comb the docs and verify every concrete claim is still grounded in the codebase
argument-hint: "[path]  optional: a single doc file to audit instead of all"
---

Audit the docs for **drift**: claims that were true once but no longer match the code. The
docs are exact on purpose. They name real file paths, class and namespace names, env vars,
config keys and values, route prefixes, and Standard Recommendation (PSR) load maps such as
PSR-4. That makes each claim easy to check. It also means an old claim can look true and be
false. Compare each claim to reality. Report what no longer holds.

## Scope

Audit these unless `$1` names a single file (then audit only that):

- `CLAUDE.md` (root)
- `docs/Topics/*.md`
- `docs/*.md` and `docs/**/*.md`

Read each file fully before you judge it. The same file may qualify or scope a claim elsewhere.

## What counts as a verifiable claim (check these)

Go through each doc. List claims of these kinds, and compare each one to the actual repo.
Cite `doc:line` for the claim and the `file:line` source of truth you checked it with.

| Claim type | How to verify |
|---|---|
| **File / directory paths** (`src/...`, `config/...`, a named class file) | The path exists (Read / `ls`). |
| **Class / namespace / interface names** (`App\...`) | `grep -rn` finds the declaration where the doc implies it lives. |
| **PSR-4 mappings** | Compare to `composer.json` `autoload` / `autoload-dev`. |
| **Env var names** (`DATABASE_URL`, `OAUTH_*`, `MAILER_DSN`, and others) | `grep` in `.env`, `.env.*`, `compose*.yaml`, and the code that reads them. |
| **Config keys / values** (mcp, api_platform, security, twig) | Read the referenced `config/**/*.yaml` and confirm the key/value. |
| **Routes & prefixes** (routes.yaml, ApiPlatform `uriTemplate`) | Read `config/routes.yaml`, `config/routes/*.yaml`, and the controllers/attributes. |
| **Commands** (`composer test:coverage`, `php bin/console ...`, `./deploy.sh`, `act ...`) | The script/console command exists (`composer.json` scripts, `bin/console`). Flags match. |
| **Docker / compose** (service `app`, port `7500`, image tags) | Read `compose.yaml`, `compose.*.yaml`, `Dockerfile`. |
| **CI pipeline** (build → validate → lint yaml/twig → test:coverage → push → deploy) | Match `.github/workflows/ci.yml`. |
| **Cross-doc links** (`[...](...)`, anchors) | The target file/anchor exists. |
| **Entity / endpoint tables** | Spot-check entity classes exist under `src/Entity/` and endpoints exist as controllers or ApiPlatform operations. |

Don't try to verify soft claims: rationale, history, intent, or state on an external dev host
you can't reach. Note them as *unverifiable* instead of flagging them.

## Method

1. Build the file list (respect `$1`).
2. For each doc, list the concrete claims from the table.
3. Verify each with the cheapest reliable tool. Prefer `grep`/Read over booting anything.
   Batch independent `grep`/`ls` calls.
4. Classify every checked claim as:
   - ✅ **grounded**: matches reality,
   - ⚠️ **drifted**: contradicts reality (give the actual current value),
   - ❓ **unverifiable**: nothing in this repo can confirm it (say why).

## Output

Lead with a summary table: per doc, counts of grounded / drifted / unverifiable. Then, for
every **drifted** claim only, add a section with:

- `doc:line` and the quoted claim,
- what reality actually is now (with the `file:line` you checked),
- a concrete suggested edit.

List unverifiable claims at the end so the user knows what wasn't covered. Don't edit any docs
in this pass. Report first. If the user then asks, apply the fixes on a `docs/` branch
(commits require explicit permission per `docs/Topics/VCS.md`).
