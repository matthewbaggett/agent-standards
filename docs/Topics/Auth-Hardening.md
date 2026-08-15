# Auth Hardening

How to make sign-in and sign-up hostile to abuse, in a Symfony application. Written to be
*applied* rather than admired: every control below names what it stops, what it costs, and
what a wrong setting looks like from the outside.

The reference implementation is someones.computer, which has all of it wired; file paths in
the "as built" column point there. Nothing in the reasoning is specific to that project.

**This is about abuse, not authentication.** How identity is established — password hashing,
LDAP, OIDC, MFA — is a different topic. Everything here assumes sign-in already works and
asks the next question: what happens when somebody points a script at it.

## The order that matters

Controls are listed in descending order of value, and that order is the advice. Almost every
"we should add a CAPTCHA" conversation is really a missing rate limit, and a proof-of-work
widget bolted onto an unlimited endpoint is decoration.

| # | Control | Stops | Cost to build |
|---|---|---|---|
| 1 | [Rate limit every entry point](#1-rate-limit-every-entry-point) | Guessing, mail bombing, floods | An afternoon |
| 2 | [Make responses indistinguishable](#2-make-responses-indistinguishable) | Account enumeration | An afternoon, plus a UX decision |
| 3 | [Trust only provider-verified emails](#3-trust-only-provider-verified-emails) | OAuth account takeover | An hour, if you have OAuth |
| 4 | [Log both successes and failures](#4-log-both-successes-and-failures) | Nothing — it is how you *notice* | An hour |
| 5 | [Pin the session cookie flags](#5-pin-the-session-cookie-flags) | Session theft, CSRF | Ten minutes |
| 6 | [Proof of work on anonymous forms](#6-proof-of-work-on-anonymous-forms) | Drive-by form spam | Half a day |

---

## 1. Rate limit every entry point

`composer require symfony/rate-limiter`. Put every limit in **one config file** — the numbers
are a policy, and a policy spread across six call sites is one nobody reviews.

Four rules carry almost all the value:

### Limit by the victim, not just the requester

Anything that **sends mail to an address the requester names** must be limited twice: per
source *and* per target account. A per-IP limit alone still lets a botnet bury one person,
because each node stays under it — and the cost lands on your sending reputation, not the
attacker's.

Charge the **source limit first**. Otherwise one abusive host can exhaust a stranger's
per-account budget and lock them out of the only password-recovery path you have.

### Charge failure, not success, wherever success is unbounded

An API client makes an unbounded number of legitimate authenticated calls. A limiter charged
on every request throttles the honest client and leaves a guesser — who makes far fewer
requests — untouched. So bearer tokens and registry keys get a **failure-only** budget, which
is what lets it be small enough to make guessing pointless.

This needs a *peek* that does not spend. Do it by remaining count:

```php
// Correct: is there budget left?
$limiter->consume(0)->getRemainingTokens() > 0

// WRONG, and the obvious spelling: always true. Acceptance asks "are there at
// least N tokens left", and there are always at least zero. Written this way the
// limiter is present in the code, passes a careless test, and never once refuses.
$limiter->consume(0)->isAccepted()
```

### Key on the real client, and never store the identifier raw

`$request->getClientIp()`, **not** `REMOTE_ADDR` — with TLS terminated upstream the raw
address is the load balancer's, so keying on it collapses the whole internet into one bucket
and the first abuser locks out everybody. That reads as an outage, not as a limit working.
This only works if `trusted_proxies` is configured; the two settings are load-bearing
together.

Hash any identifier before it becomes a key. The limiter's store is not the place to
accumulate every email address anybody has ever typed into a sign-in form, including the ones
with no account behind them. Lowercase and trim first, or `Alice@x.com ` and `alice@x.com`
are two budgets against one person.

### Use the framework's login throttling for sign-in itself

`login_throttling` does one thing a hand-rolled listener usually forgets: it **resets the
counter on a successful login**, so somebody who mistypes their password four times and then
gets it right is not locked out of their own account. Point it at your own limiters via
`DefaultLoginRateLimiter` so the numbers stay in the one config file.

Prefer a longer window to a bigger limit. Password guessing is patient: 5-per-minute permits
7,200 guesses a day against one account, where 5-per-15-minutes permits 480.

### Sizing

Set a limit by **what the legitimate worst case does**, not by what feels safe. A limit tuned
below real use is an outage that only fires for the unlucky — a shared office, a university,
a mobile carrier's CGNAT. Reasonable starting points:

| Surface | Key | Limit | Why |
|---|---|---|---|
| Sign-in | username+IP | 5 / 15 min | Resets on success, so it only bites guessing |
| Sign-in | IP | 50 / 15 min | Stops one host walking a list *across* accounts |
| Registration | IP | 5 / hour | One human makes one account; 5 covers typos and an office |
| Magic link | IP | 10 / hour | |
| Magic link | **account** | 3 / hour | The one that actually protects a person |
| Confirmation resend | account | 3 / hour | About mail volume, not the target |
| Bearer / API key | IP, **failures only** | 10 / 5 min | A valid token costs nothing |

**Storage must be shared across nodes.** A per-container store means each limit is really
"limit × number of replicas". Point the limiter pool at whatever backend every node sees.

> **As built:** `config/packages/rate_limiter.yaml`, `src/Security/Throttle/AuthThrottle.php`.
> One service owns every limit so keys are built once and the whole policy is swappable in a
> functional test.

## 2. Make responses indistinguishable

A registration form that says *"an account with this email already exists"* is an oracle
anybody can ask about any address, with no account and no cost. It is usually the same
project's magic-link form that carefully avoids saying exactly that.

**The test is not "does the message differ" — it is "can the caller take a different branch".**
An enumeration leak survives being removed from the response body if it still shows in:

| Channel | The giveaway |
|---|---|
| Status code | 422 for taken, 302 for free |
| **Session** | Registering signs you in — which can only happen when the address was free |
| Timing | The free branch hashes a password; the taken branch returns immediately |
| Mail | One branch sends, the other does not |
| Exceptions | A 500 on one path only |

So: **both branches accept the submission, send exactly one email, and end on the same
signed-out page.** What differs is only what lands in whose inbox — a confirmation link for a
free address, a "somebody tried to sign up with your address" notice for a taken one.

Three details that are easy to get wrong:

- **Do not sign the new account in.** This is the load-bearing half, not a tidy-up. Any
  session that appears only for a new address says exactly what the deleted error message did.
- **Hash a throwaway password on the taken branch.** Otherwise "no account exists" is
  measurably the slower answer. It gets you *close*, not equal — the free branch also writes
  rows. What makes the remainder unexploitable is the rate limit in front of it: telling two
  near-identical timings apart needs many samples per address, and five attempts an hour does
  not supply them.
- **The notice to an existing account must carry no token.** A sign-in link there would be a
  strictly worse hole than the one being closed: an anonymous way to mail a working credential
  to any address, routed around the per-account limit precisely because it came from a
  different form.

**Usernames are a deliberate exception.** A public handle is not a secret, and answering
"taken" honestly is the only usable form. Say so in a comment so the next reader does not
think it was missed.

Assert the property, not the wording. Submit the *same address* twice — free, then taken — and
require the two responses to be byte-identical. That catches a future leak through a flash
message or a status code, which a test asserting on absent text would not.

> **As built:** `src/Service/PublicSignup.php`, and
> `testTakenAndFreeAddressesAreIndistinguishable` in the registration test.

## 3. Trust only provider-verified emails

If OAuth sign-in links a provider identity to an existing local account on an **email match
alone**, that is an account takeover on any provider whose email is self-asserted.

On GitHub the profile email is free text its owner types. `GET /user` returns it with nothing
saying so, and the common library's resource owner falls back to `/user/emails` only when the
profile email is *empty* — then takes the first entry without reading the `verified` flag
beside it. So: set your profile email to the victim's address, click "Sign in with GitHub",
receive their account. No password, nothing in their inbox.

The rule:

| Situation | Do |
|---|---|
| Identity already linked | Sign in. Key on the provider's **stable id**, never the email — so changing an address at the provider cannot walk a link onto somebody else's account |
| Verified email, no local account | Register, mark the address confirmed |
| Verified email, local account exists | Link them |
| **Unverified email, local account exists** | **Refuse.** Tell them to sign in the way they already can and link it from their profile |
| Unverified email, no local account | Register, but send the ordinary confirmation link |

**Fail closed.** A refused request, a rate-limited API, an unrecognised response shape — all
of it means unverified. That costs an honest user one confirmation email; the alternative is
that the takeover works whenever the provider is having a bad morning.

Two implementation notes:

- **Ask lazily.** Most sign-ins are by an already-linked identity, settled by the stable id
  alone. Establishing verified status costs an HTTP round-trip on GitHub, so asking eagerly
  puts one on every sign-in to compute an answer nobody reads.
- **Read the raw response, not the library's typed getters.** They look safer and are not:
  `GoogleUser::getName()` is declared `: string` and returns the response key unchecked, so an
  account with no name raises a `TypeError` out of the middle of the authenticator and 500s
  the sign-in.

> **As built:** `src/Service/OAuth/ProviderIdentityResolver.php`, `src/Service/OAuthAccountLinker.php`.

## 4. Log both successes and failures

Everything else here *prevents*; this is the only thing that lets anyone **notice**. Rate
limits refuse quietly by design, so without this a sustained attack on one account and an
ordinary Tuesday produce identical evidence: none.

Subscribe to `LoginSuccessEvent` and `LoginFailureEvent`. Log the identifier, the client IP,
the firewall, and the exception **class** (not its message — messages are user-facing strings
that get reworded; the class is what a filter can still match in a year).

- **Successes matter as much as failures.** "A hundred failures then one success" is a
  completely different event from "a hundred failures", and only one of them is over.
- **A throttled attempt deserves a louder level than a wrong password.** One is a person
  mistyping; the other is the limiter actually biting. That is the line to alert on.
- **Never call `Passport::getUser()` in the listener.** It resolves the badge, which for the
  most common failure of all — no such account — throws `UserNotFoundException`. Read
  `UserBadge::getUserIdentifier()` instead, which loads nothing. Otherwise the logging added
  to observe attacks turns every failed sign-in into a 500, and is itself the incident.

A log line rather than a database table is a deliberate trade: the logs already go somewhere
searchable and alertable, where a table needs a UI, a retention policy and a migration to
answer the same question worse. Reach for the table when you need it in-app.

> **As built:** `src/EventListener/AuthenticationLogListener.php`.

## 5. Pin the session cookie flags

Ten minutes, and worth spelling out rather than leaving as `session: true` — "whatever the
framework defaults to this major version" is not a thing to discover during an incident.

| Setting | Value | Why |
|---|---|---|
| `cookie_secure` | `auto` | Resolves to true on HTTPS. **Only correct if `trusted_proxies` is set** — without it a TLS-offloaded app sees plain HTTP, `auto` resolves to false, and the cookie ships without `Secure` |
| `cookie_httponly` | `true` | Keeps an XSS from being instant session theft |
| `cookie_samesite` | `lax` | Not `strict`: that withholds the cookie on the cross-site navigation *back* from an OAuth callback or an emailed link, turning "click the link in your email" into "you are signed out" |
| `gc_maxlifetime` | Suit the app | An idle timeout. Shorter for anything that administers infrastructure or money |

Session fixation is handled by Symfony's default `migrate` strategy — leave it alone.

## 6. Proof of work on anonymous forms

Last, and least. Be honest about what it buys:

- **It does not tell a human from a script and cannot be made to.** An attacker solves these
  server-side far faster than any browser does.
- **It ends drive-by form spam**, which is overwhelmingly dumb scripts that POST without
  running any JavaScript. Those stop dead.
- **It puts a floor under the cost of every attempt**, which multiplies with the rate limit in
  front of it.

[ALTCHA](https://altcha.org) over a hosted CAPTCHA when self-hosting matters: no third party,
nothing about the visitor leaves, works air-gapped. Server library `altcha-org/altcha`; the
browser widget is a custom element that vendors cleanly into AssetMapper.

Four things the library will not do for you:

1. **Single-use.** The library checks the signature, the solution and the expiry — and will
   happily accept the same solved payload until it expires. Solve once, replay for ten
   minutes. Mint a nonce into each challenge (inside the salt, which the signature covers) and
   burn it on redemption, checking and writing in **one step** so two simultaneous submissions
   cannot both pass.
2. **`no-store` on the challenge endpoint.** A cached challenge goes to several visitors, and
   since each is single-use the second person to submit is refused for replaying a solution
   they had every right to.
3. **Reject the empty value.** Most validators treat "empty" as "nothing to check". An absent
   payload is the single most likely thing a bot submits, so that default switches the control
   off for exactly the traffic it exists to stop.
4. **Rate limit the challenge endpoint too.** It is public and it mints signed tokens.

**No kill switch the unit or functional suite can reach.** A bypass flag on a security control
is a thing that can end up set in production, and a control disabled in every test is one whose
wiring nothing proves. Turn the *work factor* down instead (a `maxNumber` of ~100 solves in
microseconds) and have those suites solve challenges honestly.

**A browser-automation stack is the one exception** — Playwright, Cypress or Selenium driving a
real browser, not PHPUnit. Three things are true there and nowhere else:

- **The check has nothing to catch.** What proof of work stops is a script that POSTs without
  executing JavaScript, and the driver executes it. There is no version of that suite in which
  it could ever have caught anything.
- **It loses a race rather than costing time.** The driver fills a form and clicks submit in
  well under a second, while the widget still has to dynamic-import ~110KB through the import
  map, fetch a challenge and solve it. The hidden input is empty at click time and the server
  refuses a submission a human would have got through. Turning the work factor down does not
  fix that — the import and the round trip are what lose the race, so a lower number only makes
  the flake rarer and harder to read.
- **`when@test` cannot reach it.** An E2E stack runs the *built image* at `APP_ENV=prod` on
  purpose, so there is no test environment for such a block to key on. An env var read at
  runtime is the only mechanism that reaches a compiled prod container.

Build that exception so it cannot become the thing the paragraph above warns about:

| Guardrail | Why |
|---|---|
| **Default on, in the committed `.env`** | Every environment that is not that one stack keeps the check by omission; turning it off takes an explicit `ALTCHA_ENABLED=0` in that stack's compose file, next to a comment saying so |
| **Read in exactly one place** — the verify method every demanding surface already comes through | One branch to audit, rather than one per caller with a chance to miss the second |
| **The test env does not set it either** | The functional suite goes on solving challenges for real, so the control stays exercised end to end somewhere — which is what the no-kill-switch rule is actually protecting |
| **The rate limiters stay on in that stack** | They are the layer that actually holds an attacker off, and they cost the suite nothing to satisfy. The asymmetry is the point, not a half-finished job |

None of this generalises past proof of work. It is the one control here whose value against a
real browser is *zero*, which is what makes dropping it free; anything else asked for the same
treatment is being asked to stop testing something.

**Render your own hidden input and copy the solution into it**, rather than letting the widget
name its own. Otherwise the only input carrying the answer exists solely because JavaScript
ran — nothing server-rendered names the field, and a functional test has to hand-build a POST
instead of driving the real form.

Set the work factor by the slowest device you care about, not by a threat model; there is no
security cliff. ~150,000 is a fifth of a second on a mid-range phone. Run it on page load, so
the answer is ready before anybody finishes typing.

> **As built:** `src/Service/Altcha/AltchaChallenges.php`,
> `src/Validator/SolvedAltchaChallengeValidator.php`,
> `assets/controllers/altcha_controller.js`, `tests/Support/SolvesAltchaChallenges.php`; the
> browser-automation exception and the argument for it in `config/packages/altcha.yaml`,
> `.env` and `compose.ci.yaml`.

---

## Adopting this in a project

- [ ] `symfony/rate-limiter` installed; **every** anonymous or credential-checking endpoint
      has a limit — sign-in, registration, magic link, confirmation resend, bearer tokens,
      API keys, challenge endpoints
- [ ] Limits live in one config file, behind one service
- [ ] Anything that mails a named address is limited per source **and** per target
- [ ] Limiter storage is shared by every node
- [ ] `trusted_proxies` set, and limits key on `getClientIp()`
- [ ] Registration reveals nothing about whether an address is taken — including via status
      code, session, and mail
- [ ] A test asserts the two outcomes are byte-identical
- [ ] OAuth never links an existing account on an unverified email, and fails closed
- [ ] Sign-in successes *and* failures are logged with IP and identifier; throttled attempts
      are louder
- [ ] Session cookie flags pinned explicitly
- [ ] Proof of work on anonymous forms, single-use, and solved honestly by the unit and
      functional suites — no bypass flag those suites can reach
- [ ] Any browser-automation exception defaults on in the committed `.env`, is opted out in
      that one stack's config, and is read in a single place

## Deliberately not here

Worth naming so nobody thinks they were forgotten:

| Not doing | Why |
|---|---|
| Disposable-email blocklists | An arms race with a maintained list, and it mostly annoys privacy-conscious real users. An approval queue does the same job with judgement |
| IP reputation / geo-blocking | High false-positive rate, and it punishes VPN users — an odd choice for infrastructure aimed at people who run their own |
| Device fingerprinting | Tracking, for a benefit the rate limits already deliver |
| MFA | Genuinely worth having, but it is authentication rather than abuse prevention — its own piece of work |
| CAPTCHA farms as a threat | If somebody is paying humans to sign up, the approval queue is the control, not the form |

## Related

- [VCS.md](VCS.md) — the quality gate these changes have to clear before they land.
