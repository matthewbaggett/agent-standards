# Plan: Retool from `tea` to `fj`

This plan answers [issue #89](https://git.grey.ooo/Grey.ooo/agent-standards/issues/89). It
makes no code change. It maps each `tea` reference to a replacement. It splits the work into
two child issues.

Checked on 2026-10-04 on `origin/main` at `cd971ad`. The `fj` command is not installed on
the machine that wrote this plan. Every `fj` command below comes from the issue and from
the forge command section of [the version control guide](../Topics/VCS.md#vcs-first-the-command-for-each-task). Each slice must confirm the exact flags with
`fj <command> --help` before it edits a file. A command marked "verify" is a guess from the
`fj` command tree, not a tested line.

## Decisions already made

| Decision | Source |
|---|---|
| This issue ends with a plan and child issues. It changes no code | Issue #89, 2026-10-04 |
| Slice 1 moves every command that `fj` covers | Issue #89, 2026-10-04 |
| Slice 2 moves the `tea api` and `curl` gaps | Issue #89, 2026-10-04 |

## Open questions

Nobody has decided either question. Each has a recommendation.

| Open question | Recommendation |
|---|---|
| Whether `tea` stays as a documented fallback, or goes away | Keep `tea` as a fallback until slice 2 passes a live test. Then drop it. The issue says to test the new workflow live first. Dropping `tea` before that test leaves no way back |
| The order of slice 2 | The numbered list that follows |

Recommended order for slice 2:

1. CI logs. This is the bug that started the issue. `babysit-ci` and `resolve-pr-conflicts` need it.
2. Commit statuses. This is a read call and `babysit-ci` uses it.
3. Comment bodies. This is a read call and every claim check uses it.
4. Time tracking. Every pull request logs time, and the call writes data.
5. Branch protection. A person runs it by hand.

Reads come before writes. A wrong read costs nothing.

## The real list of files

The issue says 9 files. It names 12 files, and the real list is longer. A search for the word
`tea` finds 30 files and 413 lines. Some lines are prose, not commands.

The issue names `docs/Topics/VCS.md`, `CLAUDE.md`, `README.md`, `ASD-STE100.md`, and eight
skills. That is 12 files. The count of 9 in the issue is wrong. The `VCS.md` count of "about 40"
is wrong too. The file has 114 lines. Also, 18 files
that the issue does not name use `tea` too.

### Files the issue names

| File | Lines with `tea` |
|---|---|
| `docs/Topics/VCS.md` | 114 |
| `skills/issue-triage/SKILL.md` | 84 |
| `skills/resolve-pr-conflicts/SKILL.md` | 46 |
| `skills/ask-me-questions/SKILL.md` | 24 |
| `skills/triage-loop/SKILL.md` | 17 |
| `skills/babysit-ci/SKILL.md` | 14 |
| `skills/file-an-issue/SKILL.md` | 9 |
| `README.md` | 9 |
| `skills/weekly-qc/SKILL.md` | 6 |
| `skills/port-to-sw-agents/SKILL.md` | 6 |
| `CLAUDE.md` | 3 |
| `docs/Topics/ASD-STE100.md` | 2 |
| Total | 334 |

### Files the issue does not name

| File | Lines with `tea` | Kind |
|---|---|---|
| `skills/pr-patrol/SKILL.md` | 17 | Skill |
| `hooks/vcs-guard.test.sh` | 8 | Hook test |
| `hooks/vcs-guard.sh` | 6 | Hook |
| `tools/forgejo/watch-pr.test.sh` | 6 | Script test |
| `git-hooks/pre-pr` | 6 | Git hook |
| `docs/Topics/Auto-Mode.md` | 6 | Doc |
| `docs/Topics/Triage-Loop-Stalls.md` | 5 | Doc |
| `skills/triage-loop/ROUND.md` | 4 | Skill |
| `skills/ward-status/SKILL.md` | 4 | Skill |
| `tools/forgejo/watch-pr.sh` | 3 | Script |
| `docs/Topics/Story-Boards.md` | 3 | Doc |
| `.github/workflows/lint-tracker-prose.yml` | 3 | Workflow |
| `skills/self-check/SKILL.md` | 2 | Skill |
| `tools/vale/lint-prose-quality.php` | 2 | Script |
| `git-hooks/pre-push` | 1 | Git hook |
| `skills/dead-code/SKILL.md` | 1 | Skill |
| `docs/Topics/Workflow-Failure-Issues.md` | 1 | Doc |
| `docs/Topics/Prose-Primer.md` | 1 | Doc |
| Total | 79 | |

Other beds change some of these files now. Slice 1 must start from a fresh `main`.

## Reference to replacement map

Slice 1 owns each row marked `fj`. Slice 2 owns each row marked `curl`. The `{o}` and `{r}`
marks stand for the owner and the repo. Every `curl` row uses the call shown in the
[curl pattern](#the-curl-pattern).

### Slice 1: The commands `fj` covers

| `tea` command | `fj` replacement | Files that use it |
|---|---|---|
| `tea pulls <n> --fields state,mergeable,ci` | `fj pr status <n>`, and `--wait` blocks until checks end | `CLAUDE.md`, `VCS.md`, `babysit-ci`, `triage-loop`, `pr-patrol` |
| `tea pulls list --state ...` | `fj pr search [QUERY] --state open\|closed\|all`, with `-l`, `-c`, `-a`. Verified with `--help` on 2026-10-04. It has no `--fields` and no JSON output | `VCS.md`, `issue-triage`, `resolve-pr-conflicts`, `ask-me-questions`, `file-an-issue`, `triage-loop` |
| `tea pulls create --base main --title ... --description ...` | `fj pr create "<title>" --base main --head <branch> --body "<text>"` or `--body-file <file>`. The flag is `--body`, not `--description`. Verified with `--help` | `VCS.md`, `issue-triage`, `git-hooks/pre-pr` |
| `tea pulls create --draft`, `tea pulls edit --ready` | No flag. Use the `WIP:` prefix: `fj pr edit <n> title` | `VCS.md` |
| `tea pulls edit <n> --title ...` | `fj pr edit <n> title` | `VCS.md`, `issue-triage` |
| `tea pulls merge <n>` | `fj pr merge <n> --method merge\|rebase\|rebase-merge\|squash\|manual`, with `-d` to delete the branch. Verified with `--help` | `VCS.md` |
| `tea issues <n>` | `fj issue view <n>`. Add `comments` for the comment list. Verified with `--help` | `ask-me-questions`, `issue-triage` |
| `tea issues list --state ...` | `fj issue search [QUERY] --state open\|closed\|all`, with `-l`, `-c`, `-a`. Verified with `--help`. It has no `--fields` and no JSON output | `VCS.md`, `issue-triage`, `ask-me-questions`, `file-an-issue`, `resolve-pr-conflicts` |
| `tea issues create --title ... --description ...` | `fj issue create "<title>" --body "<text>"` or `--body-file <file>`. Verified with `--help` | `VCS.md`, `issue-triage`, `ask-me-questions`, `file-an-issue`, `weekly-qc` |
| `tea issues edit <n> -L ... --remove-labels ...` | `fj issue edit <n> labels --add "<label>" --rm "<label>"`. Verified with `--help` | `VCS.md`, `issue-triage`, `ask-me-questions`, `resolve-pr-conflicts` |
| `tea issues close <n>` | `fj issue close <n>` | `VCS.md` |
| `tea comments add <n> ...`, `tea comment <n> ...` | `fj issue comment <n> "<text>"` or `--body-file <file>`. `fj pr comment <n>` works the same. Verified with `--help` | `VCS.md`, `issue-triage`, `ask-me-questions`, `file-an-issue`, `resolve-pr-conflicts`, `weekly-qc` |
| `tea labels list`, `tea labels create` | `fj repo labels view`, `fj repo labels create <name> <color> -d "<text>"`. There is no `list` subcommand. Verified with `--help` | `VCS.md`, `issue-triage`, `file-an-issue` |
| Prose that names `tea` as the tool | Name `fj` | `CLAUDE.md`, `README.md`, `ASD-STE100.md`, `port-to-sw-agents`, `pr-patrol`, `ward-status`, `self-check`, `dead-code`, the other docs |

Findings from `fj --help` on 2026-10-04, before any login:

- `fj` has no `--fields` and no JSON output. A skill that reads `tea issues list --fields index,title,labels` must read the `fj issue search` text instead. Check the real output after `fj auth login`.
- `fj issue edit <n> comment` and `fj pr edit <n> comment` exist. Slice 2 can test them for comment edit.
- `tools/forgejo/watch-pr.sh` calls `tea api` for the pull request, its commit statuses, and the branch protection rule. Those are slice 2 calls. `fj pr status --wait` does not give the required-check logic or the exit codes the script gives. Slice 2 owns that script.
- Live run on 2026-10-04: `fj pr status 181 --wait` works after `fj auth login`. It prints one line for the state, `Open — Can be merged`, then one line for each check: `- Success — CI / ShellCheck (pull_request)`. Its exit code was 0 on a green PR. Nobody has checked the code for a red PR. It prints no head sha.
- Piped output has no style codes in it, but it has two faults. Each value sits inside the Unicode isolate marks U+2068 and U+2069. The text `STYLE()` appears in front of each state word. `--style minimal` and `NO_COLOR` do not remove either one. Strip both with `perl -CS -pe 's/[\x{2068}\x{2069}]//g; s/STYLE\(\)//g'`. `fj repo labels view` prints terminal colour codes even in a pipe. Strip them with `s/\e\[[0-9;]*m//g`.
- `fj issue view <n> comments` prints each comment body in full. It prints no comment id. `tea comments delete <id>` stays for a claim release, until slice 2 moves it.
- `fj pr search` and `fj issue search` print a count line, then `#<n>: <title> (by <user>)`. They print no labels, head, base, mergeable state, CI state, or milestone. The skills that read those fields keep `tea pulls list --fields ...` and `tea issues list --fields ...`. Slice 2 decides how to replace them. A reader that needs only labels runs `fj issue view <n>`.
- `fj issue edit <n> labels --add` takes one label. Nobody has tested a comma list or a repeated flag.
- `fj issue edit <n> body` takes the new body as a positional argument. It has no `--body-file`. Use `"$(cat file)"`.

Slice 1 also needs these guard changes. They are not `tea` references, but the move breaks them
if they stay.

| File | Change |
|---|---|
| `hooks/vcs-guard.sh`, `hooks/vcs-guard.test.sh` | The guard lints the text inside a `tea` command. It must lint the text inside an `fj` command too. Do this first. Without it, `fj` text skips the prose lint |
| `tools/forgejo/watch-pr.sh`, `tools/forgejo/watch-pr.test.sh` | Moved to slice 2. The script calls `tea api`, not a slice 1 command. See the findings before this table |
| `allowed-tools` lines in the skills | `Bash(tea *)` becomes `Bash(fj *)`. Keep `Bash(tea *)` while `tea` stays a fallback |

### Slice 2: The gaps that need `curl`

| `tea` command | `curl` replacement | Files that use it |
|---|---|---|
| `tea actions runs list`, `tea api .../actions/runs` | `GET /repos/{o}/{r}/actions/runs?limit=50` | `VCS.md`, `babysit-ci`, `resolve-pr-conflicts`, `triage-loop`, `weekly-qc`, `issue-triage` |
| `tea actions runs view <id>` | `GET /repos/{o}/{r}/actions/runs/{run_id}/jobs`. This is the call that breaks `tea` | `VCS.md`, `babysit-ci`, `issue-triage` |
| `tea actions runs logs <id> --job <job>` | `GET /repos/{o}/{r}/actions/jobs/{job_id}/logs` | `VCS.md`, `babysit-ci`, `resolve-pr-conflicts`, `triage-loop`, `weekly-qc` |
| `tea api /commits/<sha>/statuses` | `GET /repos/{o}/{r}/commits/{sha}/statuses` | `VCS.md`, `babysit-ci`, `resolve-pr-conflicts` |
| `tea api /issues/<n>/comments` (full bodies) | `GET /repos/{o}/{r}/issues/{n}/comments` | `VCS.md`, `README.md` |
| `tea comments list`, `tea comments ls` | `GET /repos/{o}/{r}/issues/{n}/comments`. The `tea` list cuts each body at about 80 characters | `VCS.md`, `issue-triage`, `ask-me-questions`, `resolve-pr-conflicts` |
| `tea comments edit <id>` | `PATCH /repos/{o}/{r}/issues/comments/{id}` | `issue-triage` |
| `tea comments delete <id>` | `DELETE /repos/{o}/{r}/issues/comments/{id}` | `VCS.md`, `resolve-pr-conflicts`, `README.md` |
| `tea times add <n> 1h25m` | `POST /repos/{o}/{r}/issues/{n}/times` with `{"time": <seconds>}` | `VCS.md`, `issue-triage`, `resolve-pr-conflicts`, `ask-me-questions` |
| `tea times list '#<n>' --total` | `GET /repos/{o}/{r}/issues/{n}/times`, then sum `time` with `jq` | `VCS.md`, `issue-triage`, `resolve-pr-conflicts`, `triage-loop` |
| `tea times list --mine --total` | `GET /user/times` (verify the path) | `VCS.md`, `issue-triage`, `resolve-pr-conflicts` |
| `tea api .../branch_protections` | `GET` and `POST /repos/{o}/{r}/branch_protections` | `VCS.md` |
| `tea api .../pulls/<n>` | `GET /repos/{o}/{r}/pulls/{n}` | `VCS.md`, `babysit-ci` |
| `tea api -X POST .../pulls/<n>/merge` | `POST /repos/{o}/{r}/pulls/{n}/merge` with `{"Do":"merge"}` | `VCS.md` |
| `tea api .../issues/<n>/timeline` | `GET /repos/{o}/{r}/issues/{n}/timeline` | `VCS.md` |
| `tea api -X PATCH .../labels/<id>` | `PATCH /repos/{o}/{r}/labels/{id}` | `VCS.md` |
| `tea api /admin/actions/runners` | `GET /admin/actions/runners` | `triage-loop` |
| `tea milestones list`, `tea milestones create` | `GET` and `POST /repos/{o}/{r}/milestones` | `issue-triage` |

Two findings are new. The issue does not list milestones as an `fj` gap, but its "covers well"
list has no milestone command. Slice 2 treats milestones as a gap until `fj milestone --help`
proves it wrong. The issue lists comment edit and delete in the group of commands that match `tea`. It names only
comment creation, so slice 2 also treats edit and delete as gaps until `fj` proves it wrong.

## The curl pattern

The token comes from a credential file that the user controls, such as `~/.netrc`. A command
that Claude runs never holds the token. The pattern:

```bash
curl -sS --netrc "https://git.grey.ooo/api/v1/repos/{owner}/{repo}/actions/runs/<run-id>/jobs"
curl -sS --netrc -X POST -H 'Content-Type: application/json' \
  -d '{"time": 5100}' "https://git.grey.ooo/api/v1/repos/{owner}/{repo}/issues/<idx>/times"
```

Slice 2 must check three things:

- Forgejo accepts the token from `.netrc` as the basic auth password.
- The `vcs-guard.sh` hook lints text inside a `curl` body, as it does for `tea` text.
- The auto mode rules permit `curl` to `git.grey.ooo` only.

## Child issues

| Slice | Scope | Done when |
|---|---|---|
| [1, issue #164](https://git.grey.ooo/Grey.ooo/agent-standards/issues/164) | Move every command in the slice 1 table, and the guard changes | No file in the table names a slice 1 `tea` command. The guard lints `fj` text. The tests pass |
| [2, issue #165](https://git.grey.ooo/Grey.ooo/agent-standards/issues/165) | Move every row in the slice 2 table, in the recommended order | No file names a slice 2 `tea` command. A live run shows each `curl` recipe works |

Slice 2 also settles the two open questions. It does so after the live test.

The design of the scripts that carry slice 2 is in [the script pack plan](forgejo-script-pack.md).

## Out of scope

An upstream change to `fj` that adds the log reader is separate work. The `forgejo-api` crate
already has the log functions. This repo does not track that work.
