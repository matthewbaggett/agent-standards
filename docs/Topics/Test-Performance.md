# Test performance

How to make a test suite fast without making it weaker. Read this page before you start a speed
pass on a project's tests, and before you add a slow kind of test.

The advice comes from two projects. PrintShop cut a PHPUnit run from 2m31s to 19s.
someones.computer cut a full PHPUnit run from 8m46s to 1m52s and trimmed its Playwright run.
Each number here names the project it came from. Advice marked "general practice" wasn't
measured in a grey.ooo project. Measure it before you rely on it.

## The rules

1. **Measure first.** Find the phase or the test that costs the time. Don't guess.
2. **Compare CPU time with wall time.** A run with a wall time much longer than its CPU time waits on
   something: a disk, a network, or a lock. PrintShop's suite spent 574s inside tests and 57s on
   the CPU. That gap pointed at the disk.
3. **Look for work that each test repeats.** A schema rebuild, a booted kernel, a network call,
   and a sign-up all cost the same time again for every test. They're cheaper to do once.
4. **Keep every check.** A faster suite runs the same assertions. Don't skip a test, lower a
   coverage gate, or weaken an assertion to save time.
5. **Change one thing, then measure again.** Put the before and after numbers in the pull
   request.
6. **Compare on one host.** A busy shared runner can make the same suite 5 times slower.
   someones.computer saw 2.0 minutes on one day and 10.5 on the next. Compare a before and an
   after on one host, or over many runs.

## Find the cost

| Question | How to answer it |
|---|---|
| Does the run wait or work | Compare `real` with `user` plus `sys` in `time`. A big gap means it waits |
| Which tests are slow | Run with `--log-junit=var/junit.xml`. Each `<testcase>` has a `time`. Sort on it |
| Which class is slow | Add up the `time` of each `classname`. Divide by the test count to find the cost for one test |
| Where one test spends time | Profile one file with `XDEBUG_MODE=profile`. Don't profile the whole suite |
| Which CI job sets the pace | Print a phase timing table at the end of each long job |
| Which Playwright step is slow | Use a reporter that writes the time of each step, and upload it as an artifact |

Run with coverage off (`--no-coverage`, `XDEBUG_MODE=off`) when you hunt for slow tests.
Coverage changes the shape of the profile. Measure the coverage run on its own, because CI pays
for it too.

## Unit and functional tests

### Don't rebuild the database for each test

This was the largest single gain in both projects.

A common set-up rebuilds the schema before each test. Zenstruck Foundry's `ResetDatabase` does
this by default. someones.computer's own `RecreatesSchema` did the same. A SQLite schema
rebuild took 406 ms for each test on a disk. The cost grows with the number of tables.

| Method | How it works | Note |
|---|---|---|
| Transaction rollback | Open a transaction before each test and roll it back after. Use [`dama/doctrine-test-bundle`](https://github.com/dmaicher/doctrine-test-bundle) in the test environment only | PrintShop: the run went from 2m31s to 24s, and the CPU time halved. Foundry builds the schema once for each worker when the bundle is present |
| Build once, then empty | Build the schema for the first test in a process. For each later test, delete the rows in one transaction | someones.computer: 406 ms became 10 ms for each test. Read `PRAGMA schema_version` first, and rebuild in full when it changes, so a test that alters the schema can't leak into the next test |

Prefer the rollback. Use the second method when a test commits for real, or when the project
can't use the bundle. A test that needs a real commit, or that changes the schema, must not
rely on the rollback. Give it its own handling and say why in a comment.

The bundle needs three edits when its Flex recipe isn't applied. The recipe is in the contrib
recipes. Register the bundle for the `test` environment in `config/bundles.php`, add its
extension to `phpunit.xml.dist`, and add `config/packages/test/dama.yaml` with
`enable_static_connection: true`.

### Put SQLite files in memory

Each commit to a SQLite file on a disk waits for a sync. A CI runner shares its disk with other
containers, so the suite waits on I/O and not on the CPU. A `tmpfs` removes the wait.

- Let the test bootstrap read a directory from `TEST_DB_DIR`, and fall back to `var/`.
- In a CI job that runs in a container, add `options: --tmpfs /test-db:exec,size=256m` under
  `container:` and set `TEST_DB_DIR: /test-db`.
- On a computer, use `/dev/shm`, or `--tmpfs` with `docker run`.
- A full `tmpfs` looks like an ordinary SQLite failure. Size it with room to spare.

PrintShop: 2m31s became 23s with the `tmpfs` alone. With the rollback as well, 19s.
someones.computer: the same 10598 tests took 3m55s without a `tmpfs` and opcache, and 42s with
both.

Keep opcache on for a test run. It boots the kernel many times, so it gains from cached
bytecode. Turn opcache off only for a short linter run.

### Don't call the network

A test that reaches a real service is slow, and it gives a different answer without a network.
someones.computer's admin layout ran two OAuth health checks on every render. Each admin page
in a test sent a live request to GitHub and to Google. That was about half the time of an admin
page. A `MockHttpClient` that answers like the provider removed the cost.

Look for these: health checks, version checks, webhooks, mail, a remote cache, and a stat
probe. Make the HTTP client a mock in `services_test.yaml`.

### Share expensive set-up

- Mint a costly object once for each process, and not once for each test. A 4096-bit
  certificate authority root took about 0.4 s. A test now seeds one for the process.
- Use the lowest password hash cost in the test environment. In Symfony, give the
  `bcrypt` or `auto` hasher a low `cost` under `when@test`. Add a test that guards the setting.
- Don't boot a kernel for a test that needs none. A plain unit test that extends `TestCase`
  runs in milliseconds. someones.computer's unit slice ran 3781 tests in about 10 seconds with
  no stack and no database.
- Reuse a client in a class when the tests don't mutate it.

### Things that gave nothing

Both of these gave a gain in the noise. An Xdebug profile made them look larger than they are.

- A metadata cache for Doctrine that lives for the whole process.
- `profiling_collect_backtrace: false`.

### Coverage

Coverage costs time on every run. Measure it as its own phase.

- Collect it in one job, and give other jobs `--no-coverage`.
- Reuse the report. If a later job needs the coverage of the branch under test, upload the
  Clover file from the test job and download it. Don't run the suite again.
- Cache the base branch figure by the base commit hash, so a second push to the same pull
  request doesn't run the base suite again.
- Use `pcov` for line coverage if the project doesn't need branch coverage. It costs far less
  than Xdebug. This is general practice. Check that the numbers match before you switch.

## Playwright

Playwright tests drive a real browser on a running stack. On a shared CI runner they cost
5 to 10 times more than on a laptop. someones.computer: 91 tests took 119 s on a 10 core laptop
and 682 s on a 2 core CI guest. No fixed wait explained it. The time went to page loads and
`expect` calls that wait for a busy server.

### Reduce the page loads

- **Make accounts with the request API, not the pages.** A fixture that signs up, approves, and
  signs in through the pages makes about 7 page loads for each account. Post the same forms
  through `page.request` and load one page at most. Give the fixture a switch such as
  `{ land: false }` for a test that goes to another page at once. Keep one or two specs that
  walk the real pages.
- **Don't share one signed-in account across all tests.** Many specs test first-run state, such
  as an empty organisation. A shared account changes what they prove. Share a read-only
  account only for specs that change nothing.
- **Use `storageState` for a login that many specs need and none changes.**
- **Don't write screenshots in CI.** Each capture cost about 0.1 s, 137 times a run, and the
  container threw them away. Make the helper do nothing when the `CI` variable exists.

### Reduce the server cost

- Turn off the dev profiler for test requests. A header such as `X-Profiler: off`, read by a
  listener that exists only in the dev container, saves the profile write and the toolbar
  request.
- Use the lowest password hash cost on the test stack.
- Turn off proof-of-work and rate limits on the test stack, and guard that with a test so the
  setting can't reach production.
- Warm the first authenticated page before the timed part, so a cold cache doesn't hit one
  test. Time the first hit to find out.
- Stop background probes and reapers from running at full rate on the test stack.

### Reduce the set-up

- **Build the test image while the stack boots.** The image needs nothing from the stack.
  Start the pull and build in the background, and make the build step wait for it. This saved
  about 1 minute.
- **Pin the test image and rebuild it only when its inputs change**, such as `package.json` and
  its Dockerfile. A rebuild on every run cost about 2 minutes.
- **Pull images from a registry on the local network.** An image that crosses the internet
  to each runner took 4.5 minutes.

### Workers and shards

Run the suite with one worker until the tests are safe to run in parallel. Then measure.

1. Make the tests independent. Filter by the organisation a test made, and never assume a global
   count. A spec that expects exactly one row of a kind fails at two workers.
2. Make the worker count a variable (for example `E2E_CI_WORKERS`, default 1), so a trial needs
   no commit.
3. Run the suite twice on `main` at the new count. A test that fails on one worker and passes on
   another is a bug in the test.
4. Try `--shard=1/2` over two runner slots only when the slots are free. It doubles the set-up
   cost and the load.

On a quiet laptop, someones.computer saw 2 workers take 1.3 minutes and 1 worker take 3.4
minutes. CI still uses 1 worker.

### Keep the gate

Run a subset of specs on a pull request if you wish, using a map from changed paths to specs.
Run every spec on `main` before a release. Don't skip the browser job because a diff looks
unrelated. Someones.computer measured that rule and it would have skipped 3 of 60 runs that
found a real fault.

## Panther

Panther drives a real browser from a Symfony test, with a built-in web server. This section is
general practice. No grey.ooo project has measured it. PrintShop sets `PANTHER_APP_ENV` but its
numbers aren't in this page.

- **Use it for little.** A browser test costs much more than a `WebTestCase`. Test
  behaviour that needs JavaScript with Panther. Test everything else with `WebTestCase`, which
  boots no browser and no server.
- **Keep one browser for the process.** `createPantherClient()` returns the client it already
  started, so a second call is cheap. Don't call `createAdditionalPantherClient()` or restart
  the browser unless a test needs a second session. Move to a clean page with `request()`
  between tests.
- **Point it at a server that already runs** with `PANTHER_EXTERNAL_BASE_URI`, when the stack is
  up for another reason. This skips the built-in server start.
- **Wait for a condition, not for time.** Use `waitFor()`, `waitForVisibility()`, and
  `waitForElementToContain()`. A `sleep()` is both slow and flaky.
- **Keep the browser light.** Run headless in CI. Pass flags such as `--disable-gpu` and
  `--no-sandbox` through `PANTHER_CHROME_ARGUMENTS` where the runner needs them.
- **Use the same database method as the rest of the suite.** A Panther server runs in another
  process, so a transaction rollback in the test process can't see its data. Use a
  shared `tmpfs` file and empty the tables between tests, as in the second PHPUnit method
  earlier.
- **Don't run Panther tests in the coverage job** unless they count towards the gate. They
  multiply the cost of the Xdebug run.

## Checklist for a speed pass

- [ ] Found the slow phase or test with a measurement, not a guess.
- [ ] Compared CPU time with wall time.
- [ ] Looked for a rebuild, a boot, a network call, or a sign-up that each test repeats.
- [ ] Put the database files on a `tmpfs`.
- [ ] Used a rollback or a build-once schema, and not a rebuild for each test.
- [ ] Mocked every service the tests reach by name.
- [ ] Kept every assertion, every spec on `main`, and the coverage gate.
- [ ] Measured again on the same host. Put both numbers in the pull request.
- [ ] Wrote the result down in the project's own test docs, so the next pass has a baseline.

## Where the examples live

| Project | Page |
|---|---|
| someones.computer | `docs/ci-performance-playbook.md`, `docs/testing.md`, `docs/e2e-speed.md`, `docs/ci-speed-plan.md` |
| PrintShop | `docs/Topics/Testing.md`, section "Test speed" |
