# Plan: The Forgejo script pack

This plan answers the first work item of [issue #165](https://git.grey.ooo/Grey.ooo/agent-standards/issues/165).
It's a design note. It adds no script. The user answered its open questions on 2026-10-04. See [Decisions](#decisions).
It builds on the [retool plan](tea-to-fj-retool.md), which holds the verified `fj` findings.

Written on 2026-10-04 from `origin/main`. The script list comes from a search for `tea`, `fj`,
and `curl` in `skills/*/SKILL.md` and `docs/Topics/*.md`. A flag marked "verify" isn't tested yet.

## The idea in three lines

1. A skill calls a script. It never names `fj`, `tea`, or `curl`.
2. Each script picks the first tool that works for its task: `fj`, then `tea`, then `curl --netrc`.
3. Each script prints clean tab-separated text and says on stderr which tool it used.

## Script list

The pack has 22 scripts. Reads have one script for each question, because each prints a
different table. Writes group by noun, with the verb as the first argument. Every name starts
with `forgejo-`. `{o}/{r}` comes from `git remote get-url origin`, or from `--repo owner/name`.

### Reads

| Script | Inputs | Output, one line per row |
|---|---|---|
| `forgejo-pr-status.sh` | `<n>` | One line: `state`, `draft`, `mergeable`, `conflicted_files`, `ci`, `head-sha`, `url`. `ci` is `failure`, `pending`, `warning`, `success`, or `none`. Built 2026-10-04 (issue 219) |
| `watch-pr.sh` | `<n>`, and the flags it has today | Its change lines and its RESULT line. Exit codes 0 to 4 stay. Moved onto `forgejo-lib.sh` in issue 239 |
| `forgejo-pr-list.sh` | `--state open\|closed\|all`, `--label`, `--milestone`, `--ci`, `--limit` | `index`, `title`, `head`, `base`, `mergeable`, `ci`, `labels`, `milestone`. `ci` stays empty without `--ci`, because it costs one request for each row. Built 2026-10-04 |
| `forgejo-issue-list.sh` | `--state`, `--label`, `--milestone`, `--query <text>`, `--limit` | `index`, `title`, `state`, `labels`, `milestone`. Built 2026-10-04 |
| `forgejo-issue-new.sh` | `<index>`, `--state open\|all`, `--kind issue\|any`, or `--top` | `index`, `kind`, `author`, `title`, for each issue with an index over the given one, newest first. `--top` prints the highest index. Built for the triage loop high-water mark (issue 165) |
| `forgejo-issue-view.sh` | `<n>` | Header line: `index`, `title`, `state`, `labels`, `milestone`, `id`, `url`. Then a blank line, then the body. Built 2026-10-04 |
| `forgejo-issue-timeline.sh` | `<n>` | `event-id`, `created`, `type`, `user`, `detail`. Replaces the `forgejo-comment-list.sh --timeline` idea. Built 2026-10-04 |
| `forgejo-stopwatch.sh` | `--check` | `repo`, `issue`, `seconds`, `created`. `--check` exits 2 when one runs. Built 2026-10-04 |
| `forgejo-comment-list.sh` | `<n>` | `comment-id`, `user`, `created`, and the full body on one line, with newlines as `\n` |
| `forgejo-label-list.sh` | none | `id`, `name`, `color`, `description` |
| `forgejo-milestone-list.sh` | `--state` | `id`, `title`, `state`, `open`, `closed`, `due` |
| `forgejo-ci-runs.sh` | `--branch`, `--sha`, `--status`, `--limit` | `run-id`, `index`, `status`, `branch`, `head-sha`, `title`, `url`. No `conclusion` column: the server leaves it null, so `status` holds the outcome. Built 2026-10-04 |
| `forgejo-ci-jobs.sh` | `<run-id>` | `job-id`, `name`, `status`, `attempt`. Built 2026-10-04 |
| `forgejo-ci-log.sh` | `<job-id>`, `--tail <n>` | The plain log text, as the runner wrote it. Built 2026-10-04. Makes up to three tries, because a busy server answers a log read with a 504 (issue 256) |
| `forgejo-ci-failed.sh` | `<pr-index\|sha>` | `run-id`, `job-id`, `job-name`, `first-error` for each red status. It maps the run index and job index of a status address to the ids that the API takes. It refuses to print when the run belongs to another commit. `first-error` is the first `::error::` line of the log. Built 2026-10-05 (issue 256) |
| `forgejo-statuses.sh` | `<sha>`, `--latest` | `context`, `state`, `target-url`. `--latest` keeps the newest row for each context |
| `forgejo-time-list.sh` | `<n>`, `--mine`, `--total` | `time-id`, `user`, `seconds`, `created`. `--total` prints one line: `seconds`, `h-m-s` |
| `forgejo-protection.sh` | `[branch]` | `branch`, `required-contexts` (comma list), `required-approvals`, `push`, `admins`. Exit 77 when the server refuses the token. Built 2026-10-04 (issue 241) |
| `forgejo-runners.sh` | none (admin token) | `id`, `name`, `status`, `labels`, `uuid`, `version`. Exit 77 when the server refuses the token. Built 2026-10-04 (issue 241) |

### Writes

| Script | Verbs and inputs | Output |
|---|---|---|
| `forgejo-pr.sh` | `create <title> --base --head --body-file`, `edit <n> --title`, `ready <n>`, `draft <n>`, `close <n>`, `merge <n> --method --delete-branch`, `comment <n> --body-file` | One line: the index and the web address of the new thing, or `ok` |
| `forgejo-issue.sh` | `create <title> --body-file`, `edit <n> --title --milestone`, `label <n> --add <l> --rm <l>`, `close <n>`, `comment <n> --body-file` | The same |
| `forgejo-comment.sh` | `list <n>`, `edit <comment-id> --body-file`, `delete <comment-id>` | The `list` rows, or `ok` |
| `forgejo-label.sh` | `list`, `create <name> <color> --desc`, `rename <id> <name>` | The `list` rows, or `ok` |
| `forgejo-milestone.sh` | `list --state`, `view <id\|title>`, `create <title> --due --desc` | The `list` and `view` rows, or `ok` |
| `forgejo-time.sh` | `add <n> <duration>`, for example `1h25m`, then `list [<n>] [--mine]` and `total [<n>] [--mine]` | `ok` and the new total, or the `list` and `total` rows. `list` adds a fifth column, `issue`, so a list for the whole repo says which issue each entry belongs to |

`forgejo-workflow.sh dispatch <file> --ref <branch>` starts one manual run of a workflow. It sends no text,
so it has no lint step. It uses `tea api`, then `curl`, and makes one attempt. Built for issue 165, because the
triage-loop skill started a run with a one-off `tea` line.

`comment` verbs in `forgejo-pr.sh` and `forgejo-issue.sh` print the comment id. A claim release needs it.

### What each skill task maps to

| Task the skills use today | Script |
|---|---|
| PR state, mergeable, CI (`tea pulls <n> --fields`) | `forgejo-pr-status.sh` |
| Wait on one PR | `watch-pr.sh` |
| List PRs or issues with fields (`tea ... list --fields`) | `forgejo-pr-list.sh`, `forgejo-issue-list.sh` |
| Read one issue, search issues | `forgejo-issue-view.sh`, `forgejo-issue-list.sh --query` |
| Create, edit, close, comment, merge, ready | `forgejo-pr.sh`, `forgejo-issue.sh` |
| Labels: add, remove, list, create | `forgejo-issue.sh label`, `forgejo-label-list.sh`, `forgejo-label.sh` |
| Milestones: list, create, set | `forgejo-milestone-list.sh`, `forgejo-milestone.sh`, `forgejo-issue.sh edit --milestone` |
| Commit statuses | `forgejo-statuses.sh` |
| CI runs, jobs, logs | `forgejo-ci-runs.sh`, `forgejo-ci-jobs.sh`, `forgejo-ci-log.sh` |
| Comment list, edit, delete | `forgejo-comment-list.sh`, `forgejo-comment.sh` |
| Time add, list, total | `forgejo-time.sh`, `forgejo-time-list.sh` |
| Branch protection read | `forgejo-protection.sh` |
| Issue timeline (stale claim check) | `forgejo-issue-timeline.sh` |
| Stopwatch check | `forgejo-stopwatch.sh --check` |
| Runner list (`triage-loop`) | `forgejo-runners.sh` |
| New issues since an index, the high-water mark (`triage-loop`) | `forgejo-issue-new.sh` |
| Start a manual workflow run (`triage-loop`) | `forgejo-workflow.sh` |

`bin/ward-table.sh` calls `tea api` for the PR and its statuses. It becomes a caller of
`forgejo-pr-status.sh` and `forgejo-statuses.sh` in the last PR of the build order.

## Tool order

**Rule: a script tries `fj`, then `tea`, then `curl --netrc`. It uses the first tool that
exists on the machine, has a login, and covers every column the script prints.** Coverage decides, not
taste. If `fj` can't print a column, the script skips `fj` for that call.

| Task | `fj` | `tea` | `curl` | Result |
|---|---|---|---|---|
| PR and issue create, edit title, close, comment, merge | Yes | Yes | Yes | `fj` |
| Issue labels add and remove | Yes | Yes | Yes | `fj` |
| `forgejo-pr-status.sh` | `fj pr status` prints state and checks, but no head sha | `tea api` for the PR | Yes | `tea`, then `curl`. `fj pr status` prints no head sha, no `mergeable`, and no `conflicted_files`, so it can't fill a column. Decided in the build of 2026-10-04 |
| Single issue view, comments by text | Yes, but no comment id, no global id, and no JSON | No | Yes | `tea`, then `curl`. `forgejo-issue-view.sh` prints the global id and the web address, which `fj issue view` doesn't give. Decided in the build of 2026-10-04 |
| List with labels, head, base, CI, milestone | No, it prints only `#n: title (by user)` | `--fields` works | Yes | `tea`, then `curl` |
| Draft and ready | No flag. The `WIP:` title prefix is the only way | Has `--draft` on `create` only. It adds the `WIP:` prefix. Tested 2026-10-04 on `tea` 0.16.0. `fj pr create` also works with the prefix, and `fj pr edit title` or `tea api` toggles it | Yes | `forgejo-pr.sh` writes the prefix itself for every tool. `ready` and `draft` read the title, then write it, through `tea` or `curl` |
| `fj pr create`, `fj pr edit title`, `fj pr close` output | `create` prints `#<n>` once, which the script reads. `edit title` and `close` print an acknowledgement. Tested live 2026-10-04 | | | `fj` for `create`, `edit --title`, `close`. `fj pr edit body` takes the text as an argument, not a file, so a body edit uses `tea` or `curl` |
| `merge` on a draft pull request | `fj pr merge` fails with status 405. Tested live 2026-10-04 | `tea api` POST to `/merge` answered with no error and the pull request stayed unmerged | Not tested, no `~/.netrc` login | After a raw merge, the script reads the pull request back. It fails unless `merged` is true. The live test ran no merge of a ready pull request, because nobody can undo a merge |
| Label list | `fj repo labels view` prints the id, the name, and the description. It shows the colour only as a background colour code, which the strip removes | Yes | Yes | `tea`, then `curl`. Tested 2026-10-04 |
| Comment edit | `fj issue edit <n> comment <idx>` exists, but it takes the position of the comment, not its id | `tea comments edit` | Yes | `tea`, then `curl`. Tested 2026-10-04 |
| Comment delete, comment ids | No | `tea comments delete` | Yes | `tea`, then `curl` |
| Milestones | No. `fj milestone --help` says the subcommand doesn't exist. Tested 2026-10-04 | Yes | Yes | `tea`, then `curl` |
| CI runs, jobs, logs | No | `tea actions runs logs` works, `runs view` breaks | Yes | `tea api`, then `curl`. The raw log route works now. See [What the read scripts taught](#what-the-read-scripts-taught) |
| Commit statuses, branch protection, timeline, runners | No | `tea api` | Yes | `tea api`, then `curl` |
| Time tracking | No | `tea times` | Yes | `tea`, then `curl` |

`tea api` is `curl` with the `tea` login. So the two raw tasks share one helper, `forgejo_api`, which
tries `tea api` and falls back to `curl --netrc`.

**How a script says which tool it used.** It prints one line to stderr before it exits:
`forgejo: tool=fj`, `forgejo: tool=tea`, or `forgejo: tool=curl`. Stdout stays pure data. A test and a live
run read the line. `FORGEJO_TOOL=fj|tea|curl` forces one tool. This is how the "two backends"
live test of the issue runs.

**"Has a login" means:** `fj auth list` shows the host, `tea login list` shows the host, and
`~/.netrc` has a `machine git.grey.ooo` line. Tested on 2026-10-04: the first two checks work as written. The
`curl` check is only the binary, because a public repo needs no login and `--netrc` sends one when it exists.

## Output rules

| Rule | How |
|---|---|
| Plain text, tab-separated, one row per line, no header | Documented columns on the reference page |
| No terminal colour codes | `perl -CS -pe 's/\e\[[0-9;]*m//g'` |
| No U+2068 or U+2069 | `perl -CS -pe 's/[\x{2068}\x{2069}]//g'` |
| No `STYLE()` text | `perl -CS -pe 's/STYLE\(\)//g'` |
| A tab or a newline inside a field | Replace it with a space, or with `\n` in a body |
| Messages and the tool line | stderr |
| Exit codes | 0 ok, 1 call failed or not found, 64 usage error, 69 no usable tool. `watch-pr.sh` keeps 0 to 4 and 64 |

All three strips live in one function, `forgejo_clean`, in the shared library. Every script pipes
`fj` output through it. Output from `tea` and `curl` goes through it too, so one test covers all.

## Where the scripts live

| Item | Value |
|---|---|
| Folder | `tools/forgejo/` |
| Shared code | `tools/forgejo/forgejo-lib.sh`. It holds `forgejo_pick`, `forgejo_api`, `forgejo_clean`, and the repo lookup. A script sources it. Nobody runs it |
| Names | `forgejo-<noun>[-<question>].sh` for the pack. `watch-pr.sh` keeps its name, because the user named it and skills call it |
| Tests | `tools/forgejo/forgejo-<name>.test.sh`. Each stubs `fj`, `tea`, and `curl` on `PATH`, as `watch-pr.test.sh` does |
| In a consuming project | `bin/install.sh` links each script into `bin/`. A new loop in `install.sh` replaces one line for each script |

`bin/install.sh` and `.github/workflows/**` belong to PR 184 now. The build order below waits for it.

## The reference page: `docs/Topics/Forgejo-Scripts.md`

Every skill links to this one page. Its shape:

| Section | Holds |
|---|---|
| Ground rules | The tool order, the tool line, the output rules, the exit codes |
| Which script to call | A table with a row for each question, then its script. It repeats the table in this note |
| One entry for each script | Four fixed lines: **Answers**, **Call**, **Output** (the columns), **Use it when** |
| Text you send | How to pass a body: always `--body-file`. The script lints it, and the guard lints it again |
| Add a script | The rule below, and the test template |

**The rule for a person who writes a skill.**

1. Find the question in the section "Which script to call." If a script answers it, call the script.
2. Never write `fj`, `tea`, `tea api`, or `curl` for the tracker in a skill or a doc. Name the script.
3. If no script answers it, don't write a one-off line. File an issue to add a script. Then use
   the new script.
4. List `Bash(forgejo-*)` and `Bash(watch-pr.sh *)` in the skill's `allowed-tools`. Drop `Bash(tea *)`
   and `Bash(fj *)` when no other line needs them.

## The guard and auto mode

| Item | Design |
|---|---|
| Lint the text | Issue 240 built this. `hooks/vcs-guard.sh` lints the title, `--desc`, and `--body-file` of a call to `forgejo-issue.sh`, `forgejo-pr.sh`, `forgejo-comment.sh`, `forgejo-label.sh`, or `forgejo-milestone.sh`. It runs the same linter as the scripts, `tools/vale/lint-prose.sh`. A `--body-file` of a comment verb that holds one exact claim line skips the lint, through `forgejo_is_claim_line` of the library. `forgejo-time.sh` carries no prose. See [the version control page](../Topics/VCS.md#direct-tea-and-fj-writes-the-guard-refuses-them) |
| The script lints too | Decided 2026-10-04 by the user. Every write script lints every title, body, and comment before it calls any tool, through `forgejo_lint_file` in the library. A finding exits 65. A missing, not executable, or broken linter exits 69. Both send nothing. No flag or variable turns the lint off. One exception, decided 2026-10-04 by the user (issue 217): a comment of one exact claim line (`⏳ claim host=.. session=.. pid=.. since=..`) skips the lint, through `forgejo_lint_comment`. A claim line plus any other text gets the lint as a whole |
| How the lint resists a swap | The script reads the body once into a temp copy, lints the copy, and sends the copy. The linter path comes from the folder of the library, `../vale/lint-prose.sh`, never from `PATH`. The test harness runs the scripts from a copy of the folder that holds a stub linter at that path, so the scripts need no test entry |
| Why the guard stays | The script can't stop a direct `curl`. The guard is the second layer, and the one place that every tracker text must pass |
| Inline calls | Issue 240 built this, after PRs 183 and 185 had merged. The guard refuses a direct `fj` or `tea` tracker write and names the script. Every read passes. So does each write that no script covers: `tea api` GET, `tea times` reads, workflow dispatch, and an upload to `/assets`. The version control page lists them all. See decision 3 |
| Auto mode | The rule goes in the user's `~/.claude/settings.json`, as [the auto mode page](../Topics/Auto-Mode.md) requires. It lets `curl` run only when every address starts with `https://git.grey.ooo/` and the command has `--netrc`. Scripts under `tools/forgejo/` run by their path, so the rule matters only for a person's own `curl` |
| Token | The scripts never read the token. `fj` and `tea` read their own login. `curl` reads `~/.netrc` |

## Build order

Each row is one small PR. Each PR adds its scripts, their tests, and its entries on the
reference page. PR 1 created the page. Rows 0 and 1 have merged. Issue 219 (decided 2026-10-04)
pulled every read of rows 4, 5, and 6 into one pull request, with a timeline script and a
stopwatch script. Those rows show what that pull request holds.

| # | PR | Why here |
|---|---|---|
| 0 | PR 184 merges (`install.sh` and CI wiring) | It owns the files the install loop changes |
| 1 | `forgejo-lib.sh`, the stub test harness, `forgejo-statuses.sh`, and the page | The smallest read. It proves the tool order and the tool line |
| 2 | The write scripts, as several small PRs in this order: `forgejo-issue.sh`, then `forgejo-pr.sh`, then `forgejo-comment.sh`, `forgejo-label.sh`, `forgejo-milestone.sh`, and `forgejo-time.sh`. Decided 2026-10-04 by the user | Writes first. The skills need them most, and the guard must lint them before a skill sends text through a script. Each PR is live-tested on a scratch issue |
| 3 | Guard lint for the write scripts, and the auto mode text in `Auto-Mode.md`. Issue 240 built the guard lint | The guard must lint before a skill sends text through a script |
| 4 | `forgejo-ci-runs.sh`, `forgejo-ci-jobs.sh`, `forgejo-ci-log.sh`. Built in issue 219 | The CI log bug started issue #89 |
| 5 | `forgejo-pr-status.sh` and `forgejo-pr-list.sh`. Built in issue 219. `watch-pr.sh` moved onto `forgejo-lib.sh` in issue 239 | The most used reads. `watch-pr.sh` keeps its exit codes and its test |
| 6 | `forgejo-issue-list.sh`, `forgejo-issue-view.sh`, and `forgejo-issue-timeline.sh`. Built in issue 219. The comment, label, and milestone lists live in `forgejo-comment.sh`, `forgejo-label.sh`, and `forgejo-milestone.sh` | The rest of the reads that use `--fields` |
| 6b | `forgejo-stopwatch.sh`. Built in issue 219 | The stopwatch check of `VCS.md` |
| 7 | `forgejo-protection.sh` and `forgejo-runners.sh`. `forgejo-time.sh list` covers the time entries. Built in issue 241 | Small and rare. Both reads now have a script |
| 8 | Skills and docs move to the scripts, one PR for each group: the core docs, then the skills with the most lines (`issue-triage`, `resolve-pr-conflicts`), then the rest | Each PR links the page |
| 9 | `bin/ward-table.sh` calls `forgejo-pr-status.sh` and `forgejo-statuses.sh` | The last `tea api` caller |
| 10 | The guard refuses a direct `fj` or `tea` tracker write. Issue 240 built it | Only after PRs 183 and 185 merge, as the user decided. They have |

**PRs 183 and 185.** They stay on hold. After row 2 they stop being "move `tea` to `fj`" and
become a move from `tea` to the scripts. The rework for each:

1. Rebase the branch on `main`.
2. Replace each inline `fj` or `tea` line with the matching script from the table of tasks earlier in this note.
3. Add the link to `docs/Topics/Forgejo-Scripts.md` and the `allowed-tools` change.
4. Merge only after the guard of row 3 lints the script calls.

PR 183 (the four core docs) reworks first. PR 185 (the skills) reworks second. Row 8 then covers
only the files they don't touch.

### What the first write script taught

Tested live on 2026-10-04, on scratch issues. These facts shape every write script.

| Finding | Rule for the scripts |
|---|---|
| `tea api` exits 0 on a 404 and prints the error object | `forgejo_api_call` treats a body with `message`, `url`, and `errors` as a failure |
| `fj issue comment` prints no comment id | The `comment` verb uses `tea api` or `curl`. `fj` doesn't cover it |
| `fj issue edit <n> labels --add <name>` exits 0 for a label that doesn't exist | The script reads the text of `fj` and treats "doesn't exist" as a failure |
| `fj` has no `--repo` flag. It reads the repo from the git remote | `--repo` for another repo skips `fj` |
| `curl` has no login on a machine with no `~/.netrc` | A write by `curl` fails with exit 1. A read of a public repo still works |
| A write that fails and then runs on another tool can post twice | A write makes one attempt. It never falls back |
| `GET /repos/{o}/{r}/issues/{n}/comments` ignores `limit` and `page`. It returns every comment. A paging loop read the same list 20 times | `forgejo-comment.sh list` makes one request |
| The real prose linter fails the claim line `⏳ claim host=.. session=.. pid=.. since=..` on its readability checks, so a claim couldn't go through the scripts | `forgejo_lint_comment` skips the lint for a comment of one exact claim line, and only for that shape. Every other comment, and a claim line with more text, gets the full lint |
| `POST /repos/{o}/{r}/labels` accepts a second label with the same name | `forgejo-label.sh create` reads the list first. It exits 1 when the name exists |
| `POST /repos/{o}/{r}/milestones` accepts a second milestone with the same title. `due_on` needs a full time stamp, so the script sends `T00:00:00Z` | `forgejo-milestone.sh create` reads the list first. It exits 1 when the title exists |
| The time endpoints need a login, even on a public repo. A read by `curl` with no `~/.netrc` fails | `forgejo-time.sh` works through `tea` here. Only the stub test covers the `curl` path |
| `tea times list --mine` listed entries of other repos. The repo call `GET /repos/{o}/{r}/times` covers one repo, and it ignores `page` | `forgejo-time.sh --mine` filters the entries of the repo by the logged-in login. The paging loop stops when a page repeats |

### What the read scripts taught

Tested live on 2026-10-04 on `git.grey.ooo`, with reads only. These facts shape every read script.

| Finding | Rule for the scripts |
|---|---|
| `GET .../actions/runs` with no `page` ignores `limit` and returns every run: 1153 runs, 16 MB, 10 seconds. With `page=1&limit=3` it returns 3 runs. `?branch=` does nothing. `?head_sha=` and `?status=` work | `forgejo-ci-runs.sh` always sends `page` and `limit=50`, reads on until it holds enough rows, and filters by branch on its own side |
| A request of 50 runs is 750 KB, because each run carries the whole repository object. The bash expansion `${var//[[:space:]]/}` on that text ran for minutes and hung the first build of `forgejo_is_error_body` | The test of an empty body uses `grep -q '[^[:space:]]'`. `forgejo-lib.test.sh` has a speed case for a 750 KB body |
| A run has `status` (`success`, `failure`, `running`), and `conclusion`, `head_sha`, and `head_branch` are all null. `commit_sha` holds the sha. `prettyref` holds the branch name for a push run and `#<n>` for a pull request run. `id` is the global id and `index_in_repo` is the number in the web address | `forgejo-ci-runs.sh` prints both numbers and drops `conclusion`. `--branch '#222'` finds a pull request run |
| `GET .../actions/runs/{id}/jobs` takes the global run id and returns a bare array. A job has `id`, `task_id`, `attempt`, `name`, and `status` | `forgejo-ci-jobs.sh` prints `id` and `attempt` and reads a wrapped list too |
| `GET .../actions/jobs/{id}/logs` answers in plain text, through `tea api` and through `curl` with no login. The route `.../runs/{run}/jobs/{job}/logs` gives 404. The earlier claim in `VCS.md` that the raw log routes 404 is stale | `forgejo-ci-log.sh` reads the first route. The script makes no `tea actions runs logs` call |
| An unknown route answers `404 page not found` in plain text, and `tea api` exits 0. An unknown job gives `{"message":"...","url":"..."}` with no `errors` key | `forgejo_api_call` fails on the plain text. `forgejo_is_error_body` accepts an object with only `message`, `url`, and an optional `errors` |
| `GET .../issues/{n}/timeline` honours `limit` and `page`. A page past the end answers `null`, not `[]`. A label event has body `1` for added and an empty body for removed. A push event body is JSON text, `{"is_force_push":false,"commit_ids":[...]}` | `forgejo_api_pages` stops on `null`. The timeline script prints `+name`, `-name`, and `push <sha>` |
| `GET .../issues` honours `limit` and `page`. `type=issues` leaves out pull requests. `q=` searches. A label name or a milestone that doesn't exist makes no filter, and the server returns every issue | `forgejo-issue-list.sh` filters again on its own side |
| `GET .../pulls` honours `limit` and `page`, and each row has `mergeable`, `draft`, labels, and milestone | `forgejo-pr-list.sh` reads the list. It filters by label and milestone on its own side, so the result doesn't depend on a server filter that nobody tested with a real label |
| `GET .../commits/{sha}/statuses` honours `limit` and `page`: 64 rows came in two pages. The combined `.../status` view showed 20 contexts | `forgejo_ci_summary` reads every page and keeps the newest row for each context |
| `GET /user/stopwatches` gives 401 to `curl` with no login, and `[]` through `tea` while no stopwatch runs. No stopwatch ran during the test, so the row shape comes from the API documentation, and only the stub test covers it | `forgejo-stopwatch.sh` needs a `~/.netrc` line for `curl`. A live run with a running stopwatch is still to do |
| Reads of a public repo work through `curl` with no login: runs, jobs, logs, pulls, issues, and timeline | The `curl` path works for every read script except the stopwatch |
| `fj` has no JSON output, no head sha, no global id, and no raw API | No read script uses `fj`. `FORGEJO_TOOL=fj` exits 69 |

### What the last two reads taught

Tested live on 2026-10-04 on `git.grey.ooo`, with reads only (issue 241).

| Finding | Rule for the scripts |
|---|---|
| `GET .../branch_protections` gave one rule, `main`. It requires the contexts `CI / * (pull_request)` and `Lint tracker prose / * (pull_request_target)`, 0 approvals, no direct push, and no force on admins. A context is a pattern and holds spaces. `GET .../branch_protections/nope` gives the error object `The target couldn't be found.`, and `tea api` exits 0 | `forgejo-protection.sh` reads the list, joins the contexts with commas, and filters by branch on its own side. A rule name is a pattern, so a branch matches when the rule equals it or the pattern covers it |
| The branch protection list gives 401 `token is required` to `curl` with no login, even on a public repo. `tea` with a normal login reads it | A `curl` read needs a `~/.netrc` line, as the stopwatch does. The script exits 77 on the 401 |
| `GET /admin/actions/runners` gave 5 runners with an admin login. A row has `id`, `uuid`, `name`, `status` (`active`, `idle`), `version`, `labels` (a list of strings), `owner_id`, `repo_id`, `description`, and `ephemeral`. The ids come back out of order. `limit` and `page` work | `forgejo-runners.sh` reads every page and sorts by id. It prints `uuid` and `version` after the four columns of the design, because `ROUND.md` matches a job log to a runner by `uuid` |
| The repo, org, and user forms of the runners call (`repos/{o}/{r}/actions/runners`, `orgs/{o}/actions/runners`, `user/actions/runners`) all answered `[]` while the admin form listed 5 | The script uses only the admin form. A skill that reads `[]` from another form would read "no runner" wrongly |
| A second login on this machine (`forgejo-mcp`) has no `read:admin` scope. `GET /admin/actions/runners` gave 403 `token does not have at least one of required scope(s): [read:admin]`, and `tea api` exited 0 with that body. The same login read the branch protection list. The script itself ran refused only through `curl` with no login (401). The vcs-guard hook blocks a `PATH` override on a script run, so the script never ran with the second login. The stub test covers the `tea` 403 path | A script can set `FORGEJO_ERR_FILE`. Then `forgejo_api` keeps each error body in that file. If a body says the token is missing, too weak, or not an admin, the call exits 77 with one stderr line that holds the words of the server. Any other failure still exits 1. `curl` sends `--fail-with-body` only when the file exists as a variable, so no other script changes |

### What the watcher move taught

Built in issue 239. The watcher was the one script that didn't use the lib.

| Finding | Rule for the script |
|---|---|
| The old watcher read the combined view, `commits/{sha}/status?limit=100`. That view can drop a row. In the read scripts test, it showed 20 contexts where the list held 64 rows | `watch-pr.sh` reads every status through `forgejo_status_rows`. It keeps the newest row of each context, so a re-run check counts once |
| `forgejo_api` ends a failed read with `exit`. The old protection read had a fallback to an empty rule | The protection read runs in a subshell, and the fallback sits outside it. A failed read, or a 404 for an unprotected branch, means no required check |
| `forgejo_resolve_repo` read only `origin`, and the watcher has a `--remote` flag | `forgejo_resolve_repo` takes the remote name as a second argument. The default stays `origin` |
| The old watcher called `$TEA` for each read. The new one needs a host name for the lib, and a remote that's a folder gives none | A caller sets `FORGEJO_HOST` when the remote has no host. The test does so. The script no longer reads `TEA` |
| A lib read made outside a subshell keeps `FORGEJO_USED` | `finish` prints the tool line once, after the RESULT line, for exits 0 to 4. A usage error prints none |

## Decisions

The user answered the open questions on 2026-10-04.

| # | Question | Decision |
|---|---|---|
| 1 | The prefix | `forgejo-`. Decided 2026-10-04 by the user. The library variable is `FORGEJO_TOOL` |
| 2 | Writes grouped by verb or by noun | By noun, with the verb as the first argument. Decided 2026-10-04 by the user. Reads stay one for each question |
| 3 | Whether the guard refuses a direct `fj` or `tea` tracker write | Yes, but only after PRs 183 and 185 merge. Decided 2026-10-04 by the user |
| 4 | Whether `tea` stays | Yes, as the second tool. Decided 2026-10-04 by the user |
| 5 | A header line in read output | No header. A skill reads a column by position. Decided 2026-10-04 by the user |
| 6 | How a script finds the repo | From `git remote get-url origin`. `--repo owner/name` overrides it. Decided 2026-10-04 by the user |
| 7 | The name `watch-pr.sh` | It keeps its name. Decided 2026-10-04 by the user |
| 8 | Three flags have no test yet: `fj issue edit <n> comment`, `fj milestone`, and `tea pulls create --draft` | Test each with `--help` in the PR that needs it, and fix the table in this note in the same PR. Decided 2026-10-04 by the user |
