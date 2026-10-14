# Security and health checklist

A fresh, read-only agent works through this list once a week. It checks the facts in the code.
It doesn't trust the docs. The goal is to test the project's own assumptions and its
security model, and to say if the project still heads the right way.

**Rules for the agent**

- Edit no file. Write to no tracker. Return the answer only.
- Cite a file and a line for each claim. A claim with no citation counts as unknown.
- Mark each item **Pass**, **Fail**, **Unknown**, or **N/A**. Say why in one sentence.
  Treat **Unknown** as a finding. Don't guess.
- Never print a secret, a key, or a user's data. Name the place and stop.

## 1. Assumptions

List each security assumption that the docs or the code state. Examples are who the cyberattacker
is, what the server may see, and what a user may reach. For each one, say if it's still true.

| Assumption | Source | Status | Evidence |
|---|---|---|---|

## 2. Authentication

- [ ] The project names how a user proves identity, and the code matches.
- [ ] Passwords sit in the store as a slow salted hash. No plain text, no fast hash.
- [ ] A session ends at sign-out and after a set time. The cookie is `HttpOnly`, `Secure`,
      and `SameSite`.
- [ ] Sign-in, reset, and recovery have a rate limit. An error doesn't tell if an account
      exists.
- [ ] No debug login, test account, or default password works in production.
- [ ] A change of the sign-in provider or a reset can't lock out the owner or strand data.

## 3. Authorisation

- [ ] Every route, job, command, and stream topic checks who owns the data it touches.
- [ ] A signed-in user can't read or change another user's row, file, or asset by id.
- [ ] Background paths, such as queues and command-line tasks, apply the same rules as web
      requests.
- [ ] The admin role is small. The project logs each admin action.

## 4. Secrets and keys

- [ ] No secret sits in a tracked file, an image, a log, a cache, or a queue message.
- [ ] Each secret has one owner and a way to rotate. The docs say how.
- [ ] A key that protects user data never reaches disk in plain form.
- [ ] A backup holds no secret in plain form.

## 5. Data at rest and in transit

- [ ] Each store of user data matches what the docs claim. List any store the docs miss.
- [ ] Every connection that leaves the host uses Transport Layer Security (TLS) and checks the certificate.
- [ ] Exports, temporary files, and caches don't leave a plain copy behind.
- [ ] A backup exists, and someone restored it in the last quarter.

## 6. Input and output

- [ ] Queries use bound parameters. Templates escape output by default.
- [ ] Uploads have a size limit, a type check, and a safe path and name.
- [ ] A fetcher that takes a user-supplied address blocks internal addresses.
- [ ] The app doesn't read untrusted data into objects or code.

## 7. Webhooks and third parties

- [ ] Each inbound call proves who sent it, and a replay fails.
- [ ] Each outbound credential has the least access it needs.
- [ ] A third party can't make the app run code or read more than the app sends.

## 8. Dependencies and platform

- [ ] The dependency audit shows no known fault with a fix. List each one.
- [ ] The runtime, the framework, and the base image have vendor support.
- [ ] Debug mode, profiler, and dev routes are off in production.

## 9. Logging and detection

- [ ] Logs hold no secret and no user content.
- [ ] Sign-in failures, access denials, and admin actions leave a record.
- [ ] Someone gets told when a job fails or a limit trips.

## 10. Abuse limits

- [ ] Costly endpoints and jobs have a rate limit, a size limit, or a queue cap.
- [ ] One user can't fill the disk, the queue, or the model budget for all users.

## 11. Direction

Answer these four in plain words:

1. Say if the new features of the last week add attack surface faster than they add controls.
2. Name the planned work that adds a new store of user data. Say if the plan covers it.
3. Name the weakest assumption in section 1.
4. Name the one fact that would change your verdict.

## Output

End with a verdict: **On track**, **Drifting**, or **Off course**. Give the reason in three
sentences or fewer.

Then give a table of findings, worst first.

| Severity | Item | Finding | File and line | Suggested fix |
|---|---|---|---|---|

Severity is one of three levels. **High** means a user can read or change data they don't own, or a secret leaks.
**Medium** means a control is weak or missing. **Low** means a hardening gap or a stale doc. End
with the decisions that only the owner can make.
