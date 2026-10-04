---
name: weekly-qc
description: Run a QC pass on a fixed schedule that a per-push check doesn't cover (full test suite on main, a docs audit, a live-build check, a dependency scan, a flaky-test scan, a dead-code sweep, and a check for new tea and fj features), and file each regression it finds as a new Forgejo issue
argument-hint: "(no arguments, runs the full pass on main)"
allowed-tools: Bash(git *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(fj *), Bash(tea *), Bash(composer *), Bash(npm *), WebFetch, Read, Grep, Glob
---

Run a QC pass that a check on each push doesn't cover. A per-push check only tests the change
in that push. Some regressions don't come from a push at all. A dependency gets a new known
security problem, or a slow problem only shows up after many runs. This skill runs a check for
those, on a fixed schedule, driven by a Forgejo Actions cron trigger or an equivalent scheduled
call into this skill.

**This skill only finds problems. It doesn't fix them.** Fixing one is its own task, on its own
branch, through the pull request checklist in [Version Control System (VCS)
docs](../../docs/Topics/VCS.md#the-pull-request-checklist). Filing the problem, so it isn't
lost, is the deliverable here.

**This skill needs the project's own quality gate** to run the test suite. See [README.md §
Requirements on the consuming
project](https://git.grey.ooo/Grey.ooo/agent-standards#requirements-on-the-consuming-project)
for the table it reads. Add whatever running that gate needs to the `allowed-tools` line at the
top of this file.

**This pass writes to the tracker only. It touches no code, and no branch.** No `git commit`,
no `git push`. Its whole output is a set of filed issues.

---

## Phase 1: Run the full test suite on `main`

```bash
git switch main
git pull --ff-only origin main
```

Run every check in the project's quality gate table, on the whole suite, not scoped to any one
diff. A check that fails here is a regression a per-push check should have caught but didn't.
An example: a flaky test that happened to pass on its last push.

## Phase 2: Audit the docs

Run `/audit-docs`, with no argument, so it checks every doc. It reports drift. It doesn't fix
it. Carry its drifted-fact list into Phase 8 unchanged.

## Phase 3: Check the live build matches `main`

```bash
tea api "/repos/{owner}/{repo}/actions/runs?branch=main&limit=1" | jq '.workflow_runs[0] | {head_sha,status,conclusion}'   # a read, no script yet
git rev-parse origin/main
```

Compare the commit the last successful deploy or release run used with `origin/main`'s current
commit. A mismatch, with no open PR or known reason for it, is worth a filed issue. It means
what a user sees doesn't match what the repo says should ship.

## Phase 4: Check for a new dependency advisory

```bash
composer audit --format=json   # or the project's own dependency-scan command
```

Read the project's quality gate table first. Some projects name their own scan command there.
Use that one when it exists, because it's the one CI already runs.

## Phase 5: Look for a flaky test

A flaky test fails once, then passes on a retry, with no code change between the two runs. Check the last
few CI runs on `main` for a test that failed on one run and passed on the next:

```bash
tea api "/repos/{owner}/{repo}/actions/runs?branch=main&limit=10" | jq '.workflow_runs[] | {id,conclusion,created_at}'   # a read, no script yet
```

Read the failed run's log for the test name (`tea api
"/repos/{owner}/{repo}/actions/jobs/<job_id>/logs"`), then check whether a later run, on the
same commit, passed. A test that fails and passes with no code change between the two runs is
flaky.

## Phase 6: Sweep for dead code

Run `/dead-code report`. It lists the dead code that the baseline hides, and it sorts each
finding into a group. Carry its "Delete" group into Phase 8 as one issue for each package or
directory, not one issue for each finding. Skip this phase on a project with no PHP or Go code.

Note the baseline size in the output line, so that the next pass can compare. A baseline that
got bigger since the last pass is a regression. File it.

## Phase 7: Check what the `tea` and `fj` projects shipped

This repo moves its tracker work onto small scripts that wrap `fj`, `tea`, and `curl`. See
[the script pack design](../../docs/Plans/forgejo-script-pack.md). Both projects keep adding
commands. A new command can replace a script step. A removed or changed command can break
one. This phase finds both. It changes no script.

The source of news is the upstream project. The installed client isn't the source. Read the
upstream pages with `WebFetch`. Add `WebFetch` to the `allowed-tools` line if it isn't there.

| Client | Project | Releases | Default branch |
|---|---|---|---|
| `tea` | `https://gitea.com/gitea/tea` | `/releases` | `/commits/branch/main`, and `/pulls?state=closed` |
| `fj` | `https://codeberg.org/forgejo-contrib/forgejo-cli` | `/releases` | `/commits/branch/main`, and `/pulls?state=closed` |

Do these reads, in this order:

1. Find the last release or commit that an earlier pass reviewed. It sits in the "Reviewed up
   to" line of the last pass (see Output) or in the footer of an issue that pass filed. With
   no such line, review the five newest releases of each project.
2. Read the release notes and the changelog of every release newer than that point.
3. Read the commits and the merged pull requests on the default branch since the last
   reviewed release. This shows features that no release carries yet.
4. Read the open upstream issues and pull requests that touch a gap in
   [the script pack design](../../docs/Plans/forgejo-script-pack.md). Search each project for
   the gap names in that file. Examples are JSON output, a `--fields` option, raw API calls,
   time tracking, branch protection, milestones, and comment edit. Report an open pull
   request as a finding to watch. It isn't ready to use.

Report three kinds of finding:

- A new command or flag that could replace a script step. Name the step it replaces.
- A change that could break a script. Name the scripts and docs that use the command or flag.
- A command or flag that went away. Name the scripts and docs that use it.

Find the users of a command with `grep` over `skills/`, `docs/Topics/`, `bin/`, and `tools/`.
This phase reads those files. It doesn't edit them.

Treat the installed version as a side note. Run `tea --version` and `fj version`. Say whether
each installed client is behind the newest release. Say what an upgrade would add, from the
notes already read. Don't read `--help` as the source of news.

Then test each line marked "verify" in
[the script pack design](../../docs/Plans/forgejo-script-pack.md). Run the command on the
installed clients. When an upgrade is cheap, run it on the newer client too. Use a read-only
target. Use `--help` where a real run would write. Record each line as passed, failed, or not
testable, with the command and the client version. A line that passes is a finding when its
table row still holds the word verify. Say so. The design note can then drop the word.

If nothing new shipped since the last reviewed point, and each "verify" line gives the same
result as before, this phase files nothing. Say so in one line.

## Phase 8: File what this pass found

File one new issue per regression, not one issue for the whole pass. A pass that finds three
unrelated problems and files them as one issue makes each one harder to close on its own.

From Phase 7, file one issue for each finding that needs work. Three findings need work: a new command that could replace a script step, a changed or removed command that a
script uses, and a "verify" line that failed. Cite the release note, the commit, or the
upstream pull request under the first heading of the issue. End the issue with the line
`Reviewed up to: tea <release or commit>, fj <release or commit>`. A finding that needs no
work, such as a new command no script step can use, goes in the output line and not in an
issue. An unchanged pass files nothing.

Write the body to a file, then file it with `forgejo-issue.sh create`. The script lints the
title and the body, and sends nothing on a finding. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-issuesh).

```bash
cat > "$SCRATCH/issue-body.md" <<'EOF'
## What is established
- <the regression, as this pass found it>
- <the command or log that shows it> (`composer audit`, or a link to the failed run)

## Done when
- [ ] <the fix, stated as an outcome, not as "investigate X">
- [ ] <the check that proves it: a test name, or a command>

Found 2026-09-16 by the weekly-qc pass. Not tied to any one push.
EOF
forgejo-issue.sh create "<the regression, as a short statement>" --body-file "$SCRATCH/issue-body.md"
```

Put each new issue on its story board, from the repo's `docs/story-boards.md`. Use the add
route in a logged-in browser tab (see [Story-Boards.md](../../docs/Topics/Story-Boards.md)).
Don't move the card. With no logged-in tab, say so in the output. The ward's next board check
places the issue.

If an issue already tracks the same regression from an earlier pass, add a comment with the
date instead of filing a duplicate. Write the line `Still present as of <date>, in the
weekly-qc pass.` to a file. Then run `forgejo-issue.sh comment <index> --body-file <file>`.

## Output

One line per phase, stating what it checked and what it found, or that it found nothing. For
Phase 7, end the line with `Reviewed up to: tea <release or commit>, fj <release or commit>`.
The next pass starts from that point. Also state whether each installed client is behind the
newest release, and the result of each "verify" line. Then a short list of the issues filed or commented on this pass, each with a link. A pass that finds
nothing new says so in one line, rather than a silent report of five checks that all passed.
