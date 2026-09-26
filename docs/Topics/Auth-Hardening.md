# Auth hardening

How to make sign-in and sign-up hostile to abuse, in a Symfony application. Apply this doc.
Don't just admire it. Each control below names what it stops, what it costs to build, and
what a wrong setting looks like from the outside.

The reference build is someones.computer, which has every control wired in. File paths in
the "as built" column point there. Nothing in the reasoning ties to that one project.

**This is about abuse, not who you are.** How identity gets checked is a different topic.
Password hashing, the Lightweight Directory Access Protocol (LDAP), OpenID Connect (OIDC),
and Multi-Factor Authentication (MFA) all live there. Everything here assumes sign-in already
works. It asks the next question: what happens when somebody points a script at it.

## The order that matters

This list puts controls in order of value, most first, and that order is the advice. Most
"should this team add a CAPTCHA" talk is a missing rate limit in disguise. A
proof-of-work widget bolted onto an endpoint with no limit is just decoration.

| # | Control | Stops | Cost to build |
|---|---|---|---|
| 1 | [Rate limit every entry point](#1-rate-limit-every-entry-point) | Guessing, mail bombing, floods | An afternoon |
| 2 | [Make responses indistinguishable](#2-make-responses-indistinguishable) | Account enumeration | An afternoon, plus a UX choice |
| 3 | [Trust only provider-verified emails](#3-trust-only-provider-verified-emails) | OAuth account takeover | An hour, if you use OAuth |
| 4 | [Log both successes and failures](#4-log-both-successes-and-failures) | Nothing. It's how you *notice* | An hour |
| 5 | [Pin the session cookie flags](#5-pin-the-session-cookie-flags) | Session theft, Cross-Site Request Forgery (CSRF) | Ten minutes |
| 6 | [Proof of work on anonymous forms](#6-proof-of-work-on-anonymous-forms) | Drive-by form spam | Half a day |

---

## 1. Rate limit every entry point

`composer require symfony/rate-limiter`. Put every limit in **one config file**. The numbers
are a policy, and a policy spread across six call sites is one nobody reviews.

Four rules carry most of the value:

### Limit by the victim, not just the requester

Anything that **sends mail to an address the requester names** needs two limits: one per
source, and one per target account. A per-IP limit alone still lets a botnet bury one
person, since each node stays under it. The cost then lands on your sending name, not the
cyberattacker's.

Charge the **source limit first**. Otherwise one bad host can drain a stranger's per-account
budget, and lock them out of the only password recovery path you have.

### Charge failure, not success, wherever success has no limit

An API client makes an unlimited number of real, signed-in calls. A limiter charged on every
request throttles the honest client, and leaves a guesser, who makes far fewer requests,
untouched. So bearer tokens and registry keys get a **failure-only** budget. That's what lets
the budget stay small enough to make guessing pointless.

This needs a check that peeks at the budget without spending it. Do this by remaining count:

```php
// Correct: is there budget left?
$limiter->consume(0)->getRemainingTokens() > 0

// WRONG, and the obvious spelling: always true. Acceptance asks "are there at
// least N tokens left", and there are always at least zero. Written this way the
// limiter is present in the code, passes a careless test, and never once refuses.
$limiter->consume(0)->isAccepted()
```

### Key on the real client, and never store the raw identifier

Use `$request->getClientIp()`, **not** `REMOTE_ADDR`. With Transport Layer Security (TLS)
ended upstream, the raw address belongs to the load balancer. Keying on it folds the whole
internet into one bucket. The first cyberattacker then locks out everybody. That reads as an
outage, not a limit doing its job. This only works once you set `trusted_proxies`. The two
settings hold each other up.

Hash any identifier before it becomes a key. The limiter's store isn't the place to pile up
every email address anyone has typed into a sign-in form. That includes the ones with no
account behind them. Lowercase and trim first, or `Alice@x.com` and `alice@x.com` become two
budgets for one person.

### Use the framework's login throttling for sign-in itself

`login_throttling` does one thing a hand-built listener usually forgets. It **resets the
counter on a successful login**, so someone who mistypes their password four times, then
gets it right, doesn't get locked out of their own account. Point it at your own limiters
through `DefaultLoginRateLimiter`, so every number still lives in the one config file.

Pick a longer window over a bigger limit. Password guessing takes its time. Five guesses a
minute permits 7,200 guesses a day on one account. Five guesses per 15 minutes permits 480.

### Sizing

Pick a limit that matches **what a real, legitimate worst case looks like**, not what feels
safe. A
limit tuned below real use turns into an outage that only hits the unlucky: a shared office,
a university, a mobile carrier's shared address pool. Reasonable starting points:

| Surface | Key | Limit | Why |
|---|---|---|---|
| Sign-in | username+IP | 5 / 15 min | Resets on success, so it only bites a guesser |
| Sign-in | IP | 50 / 15 min | Stops one host walking a list *across* accounts |
| Registration | IP | 5 / hour | One person makes one account. 5 covers typos and one office |
| Magic link | IP | 10 / hour | |
| Magic link | **account** | 3 / hour | The one that actually protects a person |
| Confirmation resend | account | 3 / hour | About mail volume, not the target |
| Bearer / API key | IP, **failures only** | 10 / 5 min | A valid token costs nothing |

**Every node must share the same storage.** A per-container store turns each limit into
"limit times the number of copies running." Point the limiter pool at a store every node can
see.

> **As built:** `config/packages/rate_limiter.yaml`, `src/Security/Throttle/AuthThrottle.php`.
> One service owns every limit, so keys get built once, and the whole policy stays swappable
> in a functional test.

## 2. Make responses indistinguishable

A registration form that says *"an account with this email already exists"* is a free oracle.
Anyone can ask it about any address. It costs nothing, and needs no account. It's usually the
same project's magic-link form that dodges saying that exact thing with care.

**The real test isn't "does the wording differ." It's "can the caller take a different
branch."** An enumeration leak survives its removal from the response body, if it still shows
up in one of these:

| Channel | The giveaway |
|---|---|
| Status code | 422 for taken, 302 for free |
| **Session** | Registering signs you in. That can only happen when the address was free |
| Timing | The free branch hashes a password. The taken branch returns right away |
| Mail | One branch sends mail. The other one doesn't |
| Exceptions | A server error on one path only |

So: **both branches accept the form, send exactly one email, and land on the same signed-out
page.** Only one thing differs: who gets what in their inbox. A free address gets a
confirmation link. A taken one gets a "somebody tried to sign up with your address" notice.

Three details are easy to get wrong:

- **Don't sign the new account in.** This is the load-bearing half, not a tidy-up step. Any
  session that shows up only for a new address says the same thing the deleted error message
  did.
- **Hash a throwaway password on the taken branch too.** Otherwise "no account exists" turns
  out to be the measurably faster answer. This closes most of the gap, but not the whole gap,
  since the free branch also writes rows. The rate limit in front of it makes the rest of the
  gap safe. Telling two near-identical timings apart needs many tries at one address. Five
  tries an hour doesn't give a cyberattacker that many.
- **The notice sent to an existing account must carry no token.** A sign-in link there would
  open a hole worse than the one you just closed. It would give an anonymous way to mail a
  working credential to any address. It would also skip the per-account limit, since it comes
  in through a different form.

**Usernames are the one deliberate exception.** A public handle isn't a secret. Telling
someone the plain truth that it's taken is the only workable choice. Note this in a comment, so the
next reader doesn't think the team missed it.

Test the property itself, not the wording. Submit the *same address* twice, once while free
and once after it's taken, and require the two responses to come back byte-for-byte the same.
That catches a future leak through a flash message or a status code, in a way a test that
checks for absent text never would.

> **As built:** `src/Service/PublicSignup.php`, and
> `testTakenAndFreeAddressesAreIndistinguishable` in the registration test.

## 3. Trust only provider-verified emails

Say an OAuth sign-in links a provider identity to an existing local account on an **email
match alone**. That's an account takeover, on any provider whose email field is
self-declared.

On GitHub, the profile email is free text its owner types in. `GET /user` returns it with no
flag saying whether it's checked. The common library's own lookup falls back to
`/user/emails` only when the profile email is *empty*, then takes the first entry without
reading the `verified` flag next to it. So: put the victim's address in your profile email,
select "Sign in with GitHub," and you receive their account. No password, and nothing lands
in their inbox.

The rule:

| Situation | Do |
|---|---|
| Identity already linked | Sign in. Key on the provider's **stable id**, never the email, so a changed address at the provider can't walk a link onto somebody else's account |
| Verified email, no local account | Register, and mark the address confirmed |
| Verified email, local account exists | Link them |
| **Unverified email, local account exists** | **Refuse.** Tell them to sign in the way they already can, and link the account from their profile |
| Unverified email, no local account | Register, but send the ordinary confirmation link |

**Fail closed.** A refused request, a rate-limited API call, a response shape you don't
recognize: treat all that as unverified. That costs an honest user one confirmation email.
The other choice is that the takeover works whenever the provider is having a bad morning.

Two build notes:

- **Ask only when you must.** Most sign-ins come from an already-linked identity, settled by
  the stable id alone. Working out verified status costs an HTTP round trip on GitHub, so
  asking every time puts that cost on a sign-in that never needed an answer.
- **Read the raw response, not the library's own typed getters.** They look safer, but
  aren't. `GoogleUser::getName()` carries a `: string` return type, and hands back the
  response key with no check. An account with no name raises a `TypeError` out of the middle
  of the login code, and returns a server error to the sign-in.

> **As built:** `src/Service/OAuth/ProviderIdentityResolver.php`, `src/Service/OAuthAccountLinker.php`.

## 4. Log both successes and failures

Every other control here *prevents*. This is the only one that lets anyone **notice**. Rate
limits refuse with no fuss, by design, so with no log, a sustained attack on one account and
an ordinary Tuesday leave the same evidence behind: none.

Subscribe to `LoginSuccessEvent` and `LoginFailureEvent`. Log the identifier, the client IP,
the firewall, and the exception **class**, not its message. A message is a user-facing string
that gets reworded over time. A class name is what a filter can still match a year from now.

- **Successes matter as much as failures.** "A hundred failures, then one success" is a fully
  different event from "a hundred failures." Only one of them is over.
- **A throttled attempt deserves a louder log level than a wrong password.** One is a person
  mistyping. The other is the limiter actually biting. That's the line worth a page to
  someone.
- **Never call `Passport::getUser()` in the listener.** It resolves the badge, and for the
  most common failure of all, no such account, that throws `UserNotFoundException`. Read
  `UserBadge::getUserIdentifier()` instead, which loads nothing. Otherwise the logging you
  added to watch attacks turns every failed sign-in into a server error, and becomes the
  incident itself.

A log line, rather than a database table, is a choice made on purpose. The logs already go
somewhere searchable, where a table would need a UI, a retention policy, and a migration, all
to answer the same question worse. Reach for a table only once you need it inside the app
itself.

> **As built:** `src/EventListener/AuthenticationLogListener.php`.

## 5. Pin the session cookie flags

Ten minutes of work, worth spelling out rather than leaving as `session: true`. "Whatever the
framework defaults to this major version" isn't a setting worth discovering mid-incident.

| Setting | Value | Why |
|---|---|---|
| `cookie_secure` | `auto` | Resolves to true on HTTPS. **Only correct once you set `trusted_proxies`.** Without it, a TLS-ended app sees plain HTTP, `auto` resolves to false, and the cookie ships with no `Secure` flag |
| `cookie_httponly` | `true` | Keeps an XSS bug from turning straight into session theft |
| `cookie_samesite` | `lax` | Not `strict`. That setting withholds the cookie on the cross-site trip *back* from an OAuth callback, or from a link in an email. It turns "select the link in your email" into "you're signed out" |
| `gc_maxlifetime` | Fits your app | An idle timeout. Keep it shorter for anything that runs infrastructure or money |

Symfony's default `migrate` strategy already handles session fixation. Leave it alone.

## 6. Proof of work on anonymous forms

Last on this list, and least in value. Be honest about what it buys you:

- **It can't tell a human from a script, and never will.** A cyberattacker solves these
  server-side far faster than any browser ever could.
- **It ends drive-by form spam,** which is mostly mindless scripts that submit a form with no
  JavaScript running at all. Those stop dead.
- **It puts a floor under the cost of every attempt,** and that floor multiplies with the
  rate limit sitting in front of it.

Prefer [ALTCHA](https://altcha.org) over a hosted CAPTCHA when self-hosting matters: no third
party, nothing about the visitor leaves your system, and it works air-gapped. Use the
`altcha-org/altcha` server library. Its browser widget is a custom element that vendors
cleanly into AssetMapper.

Four things the library won't do for you:

1. **Make it single-use.** The library checks the signature, the answer, and the expiry. It
   will accept the same solved payload again and again until it expires. Solve it once, and
   replay it for ten minutes. Mint a nonce into each challenge, inside the salt the signature
   covers. Burn it on redemption, checking and writing in **one step**, so two submissions at
   once can't both pass.
2. **Set `no-store` on the challenge endpoint.** A cached challenge reaches several visitors,
   and since each challenge is single-use, whoever submits second gets refused for replaying
   a solution they had every right to try.
3. **Reject the empty value.** Most validators treat "empty" as "nothing to check." An absent
   payload is the single most likely thing a bot submits, so that default switches the
   control off for exactly the traffic it exists to stop.
4. **Rate limit the challenge endpoint too.** It's public, and it mints signed tokens.

**Give it no kill switch the unit or functional suite can reach.** A bypass flag on a
security control is a thing that can end up set in production. A control turned off in every
test is a control whose wiring nothing has proven. Turn the *work factor* down instead (a
`maxNumber` around 100, which solves in microseconds), and let those suites solve real
challenges.

**One browser-automation stack is the sole exception:** Playwright, Cypress, or Selenium
driving a real browser, not PHPUnit. Three things hold true there, and nowhere else:

- **The check has nothing to catch.** Proof of work stops a script that submits with no
  JavaScript running, and the driver runs real JavaScript. No version of that suite could
  ever have caught anything here.
- **It loses a race instead of costing time.** The driver fills a form and selects submit in
  well under a second. Meanwhile, the widget still has to load about 110KB through the
  import map, fetch a challenge, and solve it. The hidden field sits empty at that moment,
  and the server refuses a submission a real person would have gotten through. Turning the
  work factor down doesn't fix this. The load and the round trip are what lose the race, so a
  lower number only makes the flake rarer, and harder to spot.
- **`when@test` can't reach it.** An end-to-end stack runs the *built image* at
  `APP_ENV=prod` on purpose, so there's no test environment for a block like this to key on.
  An env var read at runtime is the only thing that reaches a compiled, production container.

Build that one exception so it can't turn into the thing the last paragraph warns about:

| Guardrail | Why |
|---|---|
| **Default on, in the committed `.env`** | Every environment other than that one stack keeps the check by default. Turning it off takes an explicit `ALTCHA_ENABLED=0` in that stack's compose file, next to a comment that says so |
| **Read it in exactly one place**, the verify method every demanding surface already goes through | One branch to check, instead of one per caller with a chance to miss the second |
| **The test environment doesn't set it either** | The functional suite keeps solving real challenges, so the control stays exercised end to end somewhere. That's the actual thing the no-kill-switch rule protects |
| **The rate limiters stay on in that stack** | They're the layer that actually holds a cyberattacker off, and they cost the suite nothing to pass. That gap in cost is the point, not a job left half done |

None of this carries past proof of work. It's the one control here whose value, faced with a
real browser, sits at *zero*, which is what makes dropping it free. The same request anywhere
else amounts to asking you to stop testing something real.

**Render your own hidden input, and copy the answer into it yourself,** rather than letting
the widget name its own field. Otherwise the only field carrying the answer exists purely
because JavaScript ran. Nothing server-rendered names that field, and a functional test has
to hand-build a submission instead of driving the real form.

Pick the work factor by the slowest device you care about, not by a threat model. There's no
security cliff here. About 150,000 takes a fifth of a second on a mid-range phone. Run it on
page load, so the answer sits ready before anyone finishes typing.

> **As built:** `src/Service/Altcha/AltchaChallenges.php`,
> `src/Validator/SolvedAltchaChallengeValidator.php`,
> `assets/controllers/altcha_controller.js`, `tests/Support/SolvesAltchaChallenges.php`. The
> browser-automation exception, and the case for it, live in `config/packages/altcha.yaml`,
> `.env`, and `compose.ci.yaml`.

---

## Adopting this in a project

- [ ] `symfony/rate-limiter` installed. **Every** anonymous or credential-checking endpoint
      has a limit: sign-in, registration, magic link, confirmation resend, bearer tokens,
      API keys, challenge endpoints
- [ ] Limits live in one config file, behind one service
- [ ] Anything that mails a named address carries a limit **both** per source and per target
- [ ] Every node shares the same limiter storage
- [ ] `trusted_proxies` set, and limits key on `getClientIp()`
- [ ] Registration reveals nothing about whether somebody already owns an address, through
      status code, session, or mail
- [ ] A test asserts the two outcomes come back byte-for-byte the same
- [ ] OAuth never links an existing account on an unverified email, and fails closed
- [ ] The log captures sign-in successes *and* failures. Each entry carries an IP and an
      identifier. Throttled attempts log louder
- [ ] Session cookie flags pinned by name
- [ ] Proof of work sits on anonymous forms, single-use, solved for real by the unit and
      functional suites, with no bypass flag those suites can reach
- [ ] Any browser-automation exception defaults on in the committed `.env`. Only that one
      stack's config turns it off, and the code reads it in a single place

## Skipped on purpose

Worth naming, so nobody thinks the team forgot these:

| Not doing | Why |
|---|---|
| Disposable-email blocklists | An arms race with a list someone has to keep updated, and it mostly annoys privacy-minded real users. An approval queue does the same job with real judgment |
| IP reputation or geo-blocking | A high false-positive rate, and it punishes Virtual Private Network (VPN) users, an odd choice for infrastructure aimed at people who run their own |
| Device fingerprinting | Tracking, for a benefit the rate limits already deliver |
| MFA | Genuinely worth having, but it's identity, not abuse prevention. Its own piece of work |
| CAPTCHA farms as a threat | If somebody pays humans to sign up, the approval queue is the control, not the form |

## Related

- [VCS.md](VCS.md): the quality gate these changes have to clear before they land.
