---
name: weekly-qc
description: Run a QC pass on a fixed schedule that a per-push check does not cover — full test suite on main, a docs audit, a live-build check, a dependency scan, and a flaky-test scan — and file each regression it finds as a new Forgejo issue
argument-hint: "(no arguments, runs the full pass on main)"
allowed-tools: Bash(git *), Bash(tea *), Bash(composer *), Bash(npm *), Read, Grep, Glob
---

Run a QC pass that a check on each push does not cover. A per-push check only tests the change
in that push. Some regressions don't come from a push at all — a dependency gets a new known
security problem, or a slow problem only shows up after many runs. This skill runs a check for
those, on a fixed schedule, driven by a Forgejo Actions cron trigger or an equivalent scheduled
call into this skill.

**This skill only finds problems. It doesn't fix them.** Fixing one is its own task, on its own
branch, through [VCS.md's pull request
checklist](../../docs/Topics/VCS.md#the-pull-request-checklist). Filing the problem, so it isn't
lost, is the deliverable here.

**This skill needs the project's own quality gate** to run the test suite — see
[README.md § Requirements on the consuming
project](https://git.grey.ooo/Grey.ooo/agent-standards#requirements-on-the-consuming-project)
for the table it reads. Add whatever running that gate needs to `allowed-tools` above.

**This pass writes to the tracker only. It touches no code, and no branch.** No `git commit`,
no `git push`. Its whole output is a set of filed issues.

---

## Phase 1: run the full test suite on `main`

```bash
git switch main
git pull --ff-only origin main
```

Run every check in the project's quality gate table, on the whole suite, not scoped to any one
diff. A check that fails here is a regression a per-push check should have caught but didn't —
a flaky test that happened to pass on its last push, say.

## Phase 2: audit the docs

Run `/audit-docs`, with no argument, so it checks every doc. It reports drift; it doesn't fix
it. Carry its drifted-fact list into Phase 6 unchanged.

## Phase 3: check the live build matches `main`

```bash
tea api "/repos/{owner}/{repo}/actions/runs?branch=main&limit=1" | jq '.workflow_runs[0] | {head_sha,status,conclusion}'
git rev-parse origin/main
```

Check the commit the last successful deploy or release run used, against `origin/main`'s
current commit. A mismatch, with no open PR or known reason for it, is worth a filed issue — it
means what a user sees doesn't match what the repo says should ship.

## Phase 4: check for a new dependency advisory

```bash
composer audit --format=json   # or the project's own dependency-scan command
```

Read the project's quality gate table first. Some projects name their own scan command there —
use that one when it exists, since it's the one CI already runs.

## Phase 5: look for a flaky test

A flaky test fails once, then passes on a retry, with no code change in between. Check the last
few CI runs on `main` for a test that failed on one run and passed on the next:

```bash
tea api "/repos/{owner}/{repo}/actions/runs?branch=main&limit=10" | jq '.workflow_runs[] | {id,conclusion,created_at}'
```

Read the failed run's log for the test name (`tea api
"/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"`), then check whether a later run, on the
same commit, passed. A test that fails and passes with no code change between the two runs is
flaky.

## Phase 6: file what this pass found

File one new issue per regression, not one issue for the whole pass. A pass that finds three
unrelated problems and files them as one issue makes each one harder to close on its own.

```bash
tea issues create --title "<the regression, as a short statement>" --description "$(cat <<'EOF'
## What is established
- <the regression, as this pass found it>
- <the command or log that shows it> (`composer audit`, or a link to the failed run)

## Done when
- [ ] <the fix, stated as an outcome, not as "investigate X">
- [ ] <the check that proves it: a test name, or a command>

Found 2026-09-16 by the weekly-qc pass. Not tied to any one push.
EOF
)"
```

If an issue already tracks the same regression from an earlier pass, add a comment with the
date instead of filing a duplicate: `tea comment <index> "Still present as of <date>'s
weekly-qc pass."`

## Output

One line per phase, stating what it checked and what it found, or that it found nothing. Then a
short list of the issues filed or commented on this pass, each with a link. A pass that finds
nothing new says so in one line, rather than a silent report of five checks that all passed.
