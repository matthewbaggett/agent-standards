<!--
  Grey.ooo shared agent-standards: Symfony rules and known traps.
  Import only from Symfony projects: @.claude/agent-standards/frameworks/symfony/CLAUDE.md
  Add only facts you confirmed in real Symfony or API Platform behaviour, not a project opinion.
  A choice one project made belongs in that project's own docs/Topics/, not here.
-->

To start a new Symfony app on this tooling, read
[Bootstrap-Checklist.md](docs/Bootstrap-Checklist.md) first. It lists the setup choices that
keep a new project in line with the others. They cover the base image and the `sc` deploy.
They also cover local dev in `.claude/launch.json`, the `mise` pins, and the quality gate.

## Standing priorities for Symfony agents

- **Tests.** Every change comes with tests. Write unit tests for services and logic. Write
  functional tests for controllers and API Platform resources. Name any new code path that has
  no test. Do not let it slide.
- **The latest stable versions.** Use the current stable Symfony release, and the current
  stable version of each bundle. Do not stop at the lowest version that `composer.json` lets
  through. When you touch a file, name any old dependency or any deprecated call in it. Do this
  even when it is not part of the task.
- **Symfony best practice.** Follow the official Symfony Best Practices. Keep controllers thin.
  Use services, not static helpers. Use autowiring and autoconfiguration. Use attributes for
  config where that is the normal Symfony way. Put queries in Doctrine repositories. Use
  Messenger for work that runs in the background.
- **Symfony UX and Turbo before JavaScript.** Use Turbo (Drive, Frames, and Streams) and the
  Symfony UX parts first. Use Stimulus only where a page truly needs it. Use a LiveComponent for
  a page that must change live. Do not reach for a JavaScript framework or hand-written scripts.
  The aim is to keep the JavaScript code small. Question each new JavaScript dependency and each
  large script. Do not add one by default.
- **A debug toolbar in dev and test only.** Install `symfony/web-profiler-bundle` as a dev
  dependency. Register it for `dev` and `test`, and its routes for `dev`. Keep the Content
  Security Policy (CSP) strict: scripts need the nonce, and the app never gets `unsafe-inline`
  for the toolbar. See
  [Container-Health.md](../../docs/Topics/Container-Health.md#the-debug-toolbar-dev-and-test-only-under-a-strict-script-policy).
- **A health endpoint with two levels, and a container that cares.** `GET /_health` answers
  `200` and touches nothing. A deep self-test sits behind a secret header, answers JSON for each
  check, and answers `503` when one check fails. The `Dockerfile` `HEALTHCHECK` runs that
  self-test, and `compose.yaml` uses `depends_on` with `condition: service_healthy`. See
  [Container-Health.md](../../docs/Topics/Container-Health.md#the-health-endpoint-two-levels-one-guarded).
- **Migrations run when the container boots.** The entrypoint takes a lock, runs
  `doctrine:migrations:migrate`, and exits `1` with a clear message when it fails. An
  environment variable turns the step off for a worker. See
  [Container-Health.md](../../docs/Topics/Container-Health.md#migrations-at-boot-a-lock-a-switch-a-clear-failure).

## Quality gate: Config and template lints

Add `php bin/console lint:yaml config --parse-tags` to the quality gate of each Symfony project.
It finds broken YAML. Every Symfony console has this command, so every project on this
framework can run it.

**Add `php bin/console lint:twig templates` only if the project renders Twig.** Some Symfony
projects do not. A project that only serves an API may have no `templates/` folder. Then the
command has nothing to check. Base the choice on what the project does, not on Symfony alone.

## Route prefixes: A `routes.yaml` prefix does not reach every route

A `prefix:` on an import in `routes.yaml` changes only the routes that the import loads. Those
are the plain `#[Route]` attribute controllers. **API Platform has its own route loader, and it
ignores that prefix.** A project can put a prefix on a group of endpoints, for example one
prefix for each module. Then each API Platform resource must hold that prefix in its own
`uriTemplate`. No config setting does it for you.

Interchange shows this. Each `Shapeways\Deprecated\*Service` module has its own `/api/<module>`
prefix, and each of its operations repeats that prefix in its `uriTemplate`. Look for the same
shape in any project that mixes plain `#[Route]` controllers and API Platform resources under
one prefix rule.

## Full-page screenshots: Hide the debug toolbar

The web debug toolbar comes from the `web_profiler` bundle in the dev environment. It uses
`position: fixed` at the bottom of the viewport. A Playwright
`page.screenshot({ fullPage: true })` joins the whole page into one image. It does not move
fixed items to the bottom of that image. The toolbar stays where it was in the *first*
viewport. So on a page taller than one screen, the toolbar floats in the middle of the shot.
Before you take a full-page shot of a dev page, hide the toolbar or move it to the true bottom.

The fixed wrapper is `<div class="sf-toolbar">`. The content sits in a child `#sfwdt<token>`,
and the token changes on each request. So target the stable `.sf-toolbar` class, not that id:

```js
await page.addStyleTag({ content: '.sf-toolbar { display: none !important; }' });
// or, to keep it in view at the bottom of the full image:
await page.addStyleTag({ content: '.sf-toolbar { position: absolute !important; bottom: 0; }' });
```

someones.computer confirmed this (Symfony 8.1, `web_profiler` v8.1.4). Do it for each
full-page PR screenshot before a reviewer has to point out the floating bar.
