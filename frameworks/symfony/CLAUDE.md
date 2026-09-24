<!--
  Grey.ooo shared agent-standards — Symfony-specific conventions and gotchas.
  Import only from Symfony projects: @.claude/agent-standards/frameworks/symfony/CLAUDE.md
  Only add facts confirmed against actual Symfony/ApiPlatform behaviour, not project opinion —
  a project-specific architectural choice belongs in that project's own docs/Topics/, not here.
-->

Starting a new Symfony app on this tooling? See
[Bootstrap-Checklist.md](docs/Bootstrap-Checklist.md) — the running list of infra/tooling
decisions (base image, `sc` deploy, `.claude/launch.json` local dev, `mise` pins, the quality
gate shape) that keep a new project coherent with the others instead of reconciled later.

## Quality gate: config and template lints

Symfony projects add `php bin/console lint:yaml config --parse-tags` to their quality gate to
catch malformed YAML — every Symfony console has this, so it applies unconditionally to any
project on this framework.

**Only add `php bin/console lint:twig templates` if the project actually renders Twig.** Not
every Symfony project does — an API-only project (API Platform, a JSON:API backend) may have
no `templates/` directory at all, and the command has nothing to check. Gate it on the
project's own shape, not on Symfony alone.

## API Platform: `routes.yaml` prefixes don't apply to it

A `prefix:` set on a `routes.yaml` import only affects routes loaded through that mechanism —
plain `#[Route]` attribute controllers. **API Platform has its own route loader and ignores
it.** If a project's convention is to prefix a group of endpoints (e.g. by sub-project or
module name), an ApiPlatform resource must embed that prefix directly in its own
`uriTemplate`; there's no config-level shortcut. Confirmed in Interchange
(`Shapeways\Deprecated\*Service` modules, each with its own `/api/<module>` prefix baked into
every operation's `uriTemplate`) — worth checking for the same shape wherever a project mixes
plain-`#[Route]` controllers and ApiPlatform resources under a shared prefix convention.

## The Symfony Web Debug Toolbar breaks full-page screenshots

The dev-environment toolbar (`web_profiler` bundle) is `position: fixed` to the viewport
bottom. A Playwright `page.screenshot({ fullPage: true })` composites the whole scrollable
page into one image, but does not re-pin fixed-position elements to the bottom of that
composed image — the toolbar renders at its position relative to the *initial* viewport
instead, so it shows up floating mid-page in anything taller than one screen. Before a
full-page shot on a dev-environment page, hide it or force it to the true bottom:

The fixed wrapper is `<div class="sf-toolbar">` (the actual content lives in a child
`#sfwdt<token>`, `token` being per-request — target the stable `.sf-toolbar` class, not that id):

```js
await page.addStyleTag({ content: '.sf-toolbar { display: none !important; }' });
// or, to keep it visible at the bottom of the composed image:
await page.addStyleTag({ content: '.sf-toolbar { position: absolute !important; bottom: 0; }' });
```

Confirmed on someones.computer (Symfony 8.1, `web_profiler` v8.1.4) — do this proactively for
any full-page PR screenshot rather than waiting for a reviewer to point out the floating bar.

## Standing priorities for Symfony agents

- **Test coverage.** Every change ships with tests (unit for services/logic, functional/API
  tests for controllers and ApiPlatform resources). Flag untested new code paths rather than
  letting them slide.
- **Latest stable everything.** Default to the current stable Symfony LTS/release and current
  stable versions of bundles/dependencies, not whatever floor a `composer.json` constraint
  happens to allow. Flag outdated dependencies and deprecated APIs when touching a file, even
  if unrelated to the immediate task.
- **Best-practice Symfony.** Follow the official Symfony Best Practices (thin controllers,
  services over static helpers, autowiring/autoconfiguration, attribute-based config over YAML
  where idiomatic, Doctrine repositories for queries, Messenger for async work).
- **Prefer Symfony UX / Turbo over JavaScript.** Default to Turbo (Drive/Frames/Streams) and
  Symfony UX components (Stimulus only where interactivity genuinely requires it, LiveComponent
  for dynamic UI) instead of reaching for a JS framework or hand-rolled JS. The strategic intent
  is to minimize JavaScript surface area — treat a proposal to add a JS dependency or a large
  client-side script as something to question, not a default.
