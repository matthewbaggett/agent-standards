# Plan: The Forgejo script pack

This plan answers the first work item of [issue #165](https://git.grey.ooo/Grey.ooo/agent-standards/issues/165).
It's a design note. It adds no script. The user must confirm it before the first script lands.
It builds on the [retool plan](tea-to-fj-retool.md), which holds the verified `fj` findings.

Written on 2026-10-04 from `origin/main`. The script list comes from a search for `tea`, `fj`,
and `curl` in `skills/*/SKILL.md` and `docs/Topics/*.md`. A flag marked "verify" isn't tested yet.

## The idea in three lines

1. A skill calls a script. It never names `fj`, `tea`, or `curl`.
2. Each script picks the first tool that works for its task: `fj`, then `tea`, then `curl --netrc`.
3. Each script prints clean tab-separated text and says on stderr which tool it used.

## Script list

The pack has 21 scripts. Reads have one script for each question, because each prints a
different table. Writes group by noun, with the verb as the first argument. The prefix `fg-`
stands for Forgejo. `{o}/{r}` comes from the `git remote`, or from `--repo owner/name`.

### Reads

| Script | Inputs | Output, one line per row |
|---|---|---|
| `fg-pr-status.sh` | `<n>` | One line: `state`, `mergeable`, `ci`, `head-sha`. `ci` is `success`, `pending`, or `failure` |
| `watch-pr.sh` | `<n>`, and the flags it has today | Its change lines and its RESULT line. Exit codes 0 to 4 stay |
| `fg-pr-list.sh` | `--state open\|closed\|all`, `--label`, `--milestone` | `index`, `title`, `head`, `base`, `mergeable`, `ci`, `labels`, `milestone` |
| `fg-issue-list.sh` | `--state`, `--label`, `--milestone`, `--query <text>` | `index`, `title`, `state`, `labels`, `milestone` |
| `fg-issue-view.sh` | `<n>` | Header line: `index`, `title`, `state`, `labels`, `milestone`. Then a blank line, then the body |
| `fg-comment-list.sh` | `<n>` | `comment-id`, `user`, `created`, and the full body on one line, with newlines as `\n` |
| `fg-label-list.sh` | none | `id`, `name`, `color`, `description` |
| `fg-milestone-list.sh` | `--state` | `id`, `title`, `state`, `open`, `closed`, `due` |
| `fg-ci-runs.sh` | `--branch`, `--limit` | `run-id`, `status`, `conclusion`, `branch`, `head-sha`, `title` |
| `fg-ci-jobs.sh` | `<run-id>` | `job-id`, `name`, `status`, `conclusion` |
| `fg-ci-log.sh` | `<job-id>`, `--tail <n>` | The plain log text, as the runner wrote it |
| `fg-statuses.sh` | `<sha>`, `--latest` | `context`, `state`, `target-url`. `--latest` keeps the newest row for each context |
| `fg-time-list.sh` | `<n>`, `--mine`, `--total` | `time-id`, `user`, `seconds`, `created`. `--total` prints one line: `seconds`, `h-m-s` |
| `fg-protection.sh` | `[branch]` | `branch`, `required-contexts` (comma list), `required-approvals` |
| `fg-runners.sh` | none (admin token) | `id`, `name`, `status`, `labels` |

### Writes

| Script | Verbs and inputs | Output |
|---|---|---|
| `fg-pr.sh` | `create <title> --base --head --body-file`, `edit <n> --title`, `ready <n>`, `draft <n>`, `close <n>`, `merge <n> --method --delete-branch`, `comment <n> --body-file` | One line: the index and the web address of the new thing, or `ok` |
| `fg-issue.sh` | `create <title> --body-file`, `edit <n> --title --milestone`, `label <n> --add <l> --rm <l>`, `close <n>`, `comment <n> --body-file` | The same |
| `fg-comment.sh` | `edit <comment-id> --body-file`, `delete <comment-id>` | `ok` |
| `fg-label.sh` | `create <name> <color> --desc`, `rename <id> <name>` | `ok` |
| `fg-milestone.sh` | `create <title> --due` | `ok` |
| `fg-time.sh` | `add <n> <duration>`, for example `1h25m` | `ok` and the new total |

`comment` verbs in `fg-pr.sh` and `fg-issue.sh` print the comment id. A claim release needs it.

### What each skill task maps to

| Task the skills use today | Script |
|---|---|
| PR state, mergeable, CI (`tea pulls <n> --fields`) | `fg-pr-status.sh` |
| Wait on one PR | `watch-pr.sh` |
| List PRs or issues with fields (`tea ... list --fields`) | `fg-pr-list.sh`, `fg-issue-list.sh` |
| Read one issue, search issues | `fg-issue-view.sh`, `fg-issue-list.sh --query` |
| Create, edit, close, comment, merge, ready | `fg-pr.sh`, `fg-issue.sh` |
| Labels: add, remove, list, create | `fg-issue.sh label`, `fg-label-list.sh`, `fg-label.sh` |
| Milestones: list, create, set | `fg-milestone-list.sh`, `fg-milestone.sh`, `fg-issue.sh edit --milestone` |
| Commit statuses | `fg-statuses.sh` |
| CI runs, jobs, logs | `fg-ci-runs.sh`, `fg-ci-jobs.sh`, `fg-ci-log.sh` |
| Comment list, edit, delete | `fg-comment-list.sh`, `fg-comment.sh` |
| Time add, list, total | `fg-time.sh`, `fg-time-list.sh` |
| Branch protection read | `fg-protection.sh` |
| Issue timeline (stale claim check) | `fg-comment-list.sh --timeline` (verify the output) |
| Runner list (`triage-loop`) | `fg-runners.sh` |

`bin/ward-table.sh` calls `tea api` for the PR and its statuses. It becomes a caller of
`fg-pr-status.sh` and `fg-statuses.sh` in the last PR of the build order.

## Tool order

**Rule: a script tries `fj`, then `tea`, then `curl --netrc`. It uses the first tool that
exists on the machine, has a login, and covers every column the script prints.** Coverage decides, not
taste. If `fj` can't print a column, the script skips `fj` for that call.

| Task | `fj` | `tea` | `curl` | Result |
|---|---|---|---|---|
| PR and issue create, edit title, close, comment, merge | Yes | Yes | Yes | `fj` |
| Issue labels add and remove | Yes | Yes | Yes | `fj` |
| `fg-pr-status.sh` | `fj pr status` prints state and checks, but no head sha | `tea api` for the PR | Yes | `fj` for the state line, and the sha from `tea api` or `curl` |
| Single issue view, comments by text | Yes, but no comment id | No | Yes | `fj` for `fg-issue-view.sh`. Comment ids need `tea api` or `curl` |
| List with labels, head, base, CI, milestone | No, it prints only `#n: title (by user)` | `--fields` works | Yes | `tea`, then `curl` |
| Draft and ready | No flag. The `WIP:` title prefix is the only way | Has `--draft` (verify) | Yes | `fj` with the prefix |
| Label list | `fj repo labels view`, with colour codes | Yes | Yes | `fj`, after the colour strip |
| Comment edit | `fj issue edit <n> comment` exists (verify) | `tea comments edit` | Yes | `fj` if the verify passes |
| Comment delete, comment ids | No | `tea comments delete` | Yes | `tea`, then `curl` |
| Milestones | Not proven (verify with `fj milestone --help`) | Yes | Yes | `tea`, then `curl` |
| CI runs, jobs, logs | No | `tea actions runs logs` works, `runs view` breaks | Yes | `tea api`, then `curl` |
| Commit statuses, branch protection, timeline, runners | No | `tea api` | Yes | `tea api`, then `curl` |
| Time tracking | No | `tea times` | Yes | `tea`, then `curl` |

`tea api` is `curl` with the `tea` login. So the two raw tasks share one helper, `fg_api`, which
tries `tea api` and falls back to `curl --netrc`.

**How a script says which tool it used.** It prints one line to stderr before it exits:
`fg: tool=fj`, `fg: tool=tea`, or `fg: tool=curl`. Stdout stays pure data. A test and a live
run read the line. `FG_TOOL=fj|tea|curl` forces one tool. This is how the "two backends"
live test of the issue runs.

**"Has a login" means:** `fj auth list` shows the host, `tea login list` shows the host, and
`~/.netrc` has a `machine git.grey.ooo` line (verify each check).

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

All three strips live in one function, `fg_clean`, in the shared library. Every script pipes
`fj` output through it. Output from `tea` and `curl` goes through it too, so one test covers all.

## Where the scripts live

| Item | Value |
|---|---|
| Folder | `tools/forgejo/` |
| Shared code | `tools/forgejo/fg-lib.sh`. It holds `fg_pick`, `fg_api`, `fg_clean`, and the repo lookup. A script sources it. Nobody runs it |
| Names | `fg-<noun>[-<question>].sh` for the pack. `watch-pr.sh` keeps its name, because the user named it and skills call it |
| Tests | `tools/forgejo/fg-<name>.test.sh`. Each stubs `fj`, `tea`, and `curl` on `PATH`, as `watch-pr.test.sh` does |
| In a consuming project | `bin/install.sh` links each script into `bin/`. A new loop in `install.sh` replaces one line for each script |

`bin/install.sh` and `.github/workflows/**` belong to PR 184 now. The build order below waits for it.

## The reference page: `docs/Topics/Forgejo-Scripts.md`

Every skill links to this one page. Its shape:

| Section | Holds |
|---|---|
| Ground rules | The tool order, the tool line, the output rules, the exit codes |
| Which script to call | A table with a row for each question, then its script. It repeats the table in this note |
| One entry for each script | Four fixed lines: **Answers**, **Call**, **Output** (the columns), **Use it when** |
| Text you send | How to pass a body: always `--body-file`. The guard lints it |
| Add a script | The rule below, and the test template |

**The rule for a person who writes a skill.**

1. Find the question in the section "Which script to call." If a script answers it, call the script.
2. Never write `fj`, `tea`, `tea api`, or `curl` for the tracker in a skill or a doc. Name the script.
3. If no script answers it, don't write a one-off line. File an issue to add a script. Then use
   the new script.
4. List `Bash(fg-*)` and `Bash(watch-pr.sh *)` in the skill's `allowed-tools`. Drop `Bash(tea *)`
   and `Bash(fj *)` when no other line needs them.

## The guard and auto mode

| Item | Design |
|---|---|
| Lint the text | `hooks/vcs-guard.sh` already lints `fj` and `tea` text. Add one match for `fg-pr.sh` and `fg-issue.sh` with the verbs `create`, `edit`, `comment`, and `close`, and for `fg-comment.sh edit`. It lints every quoted string and every `--body-file` file, as it does for `fj`. `fg-time.sh` and the label scripts carry no prose |
| Why in the guard, not the script | The guard is the one place that every tracker text must pass. A script that lints itself can't stop a direct `curl` |
| Inline calls | While the scripts are new, a direct `fj` or `tea` write still passes the guard. After the skills move, the guard refuses a direct tracker write and names the script. This is open question 3 |
| Auto mode | The rule goes in the user's `~/.claude/settings.json`, as [the auto mode page](../Topics/Auto-Mode.md) requires. It lets `curl` run only when every address starts with `https://git.grey.ooo/` and the command has `--netrc`. Scripts under `tools/forgejo/` run by their path, so the rule matters only for a person's own `curl` |
| Token | The scripts never read the token. `fj` and `tea` read their own login. `curl` reads `~/.netrc` |

## Build order

Each row is one small PR. Each PR adds its scripts, their tests, and its entries on the
reference page. PR 1 creates the page.

| # | PR | Why here |
|---|---|---|
| 0 | PR 184 merges (`install.sh` and CI wiring) | It owns the files the install loop changes |
| 1 | `fg-lib.sh`, the stub test harness, `fg-statuses.sh`, and the page | The smallest read. It proves the tool order and the tool line |
| 2 | `fg-ci-runs.sh`, `fg-ci-jobs.sh`, `fg-ci-log.sh` | The CI log bug started issue #89 |
| 3 | `fg-pr-status.sh`, `fg-pr-list.sh`, and `watch-pr.sh` moved onto `fg-lib.sh` | The most used reads. `watch-pr.sh` keeps its exit codes and its test |
| 4 | `fg-issue-list.sh`, `fg-issue-view.sh`, `fg-comment-list.sh`, `fg-label-list.sh`, `fg-milestone-list.sh` | The rest of the reads that use `--fields` |
| 5 | `fg-time.sh`, `fg-time-list.sh`, `fg-protection.sh`, `fg-runners.sh` | Small and rare |
| 6 | `fg-pr.sh`, `fg-issue.sh`, `fg-comment.sh`, `fg-label.sh`, `fg-milestone.sh` | Writes come after reads. A wrong read costs nothing |
| 7 | Guard lint for the write scripts, and the auto mode text in `Auto-Mode.md` | The guard must lint before a skill sends text through a script |
| 8 | Skills and docs move to the scripts, one PR for each group: the core docs, then the skills with the most lines (`issue-triage`, `resolve-pr-conflicts`), then the rest | Each PR links the page |
| 9 | `bin/ward-table.sh` calls `fg-pr-status.sh` and `fg-statuses.sh` | The last `tea api` caller |

**PRs 183 and 185.** They stay on hold. After PR 6 they stop being "move `tea` to `fj`" and
become a move from `tea` to the scripts. The rework for each:

1. Rebase the branch on `main`.
2. Replace each inline `fj` or `tea` line with the matching script from the table of tasks earlier in this note.
3. Add the link to `docs/Topics/Forgejo-Scripts.md` and the `allowed-tools` change.
4. Merge only after the guard of PR 7 lints the script calls.

PR 183 (the four core docs) reworks first. PR 185 (the skills) reworks second. Row 8 then covers
only the files they don't touch.

## Open questions

Nobody has decided these. Each has a recommendation.

| # | Question | Recommendation |
|---|---|---|
| 1 | The prefix. `fg-` is short. `forgejo-` is clearer | `fg-`. A skill line stays short, and the page explains it |
| 2 | One script for each verb for writes, or one script for each noun | One for each noun, with the verb first. It keeps the pack at 21 and the guard match short. Reads stay one for each question |
| 3 | Whether the guard refuses a direct `fj` or `tea` tracker write after the skills move | Yes, but only after row 8 merges. Until then it only warns. The user asked that no skill names the tool |
| 4 | Whether the first line of a read can be a header | No header. A skill reads a column by position, and the page names the columns. A header breaks `sort` and `wc -l` |
| 5 | How a script finds the repo | From `git remote get-url origin`. `--repo owner/name` overrides it. `{owner}/{repo}` from `tea` isn't safe in a worktree outside a clone |
| 6 | Whether `tea` stays after the pack passes its live test | Yes, as the second tool. The pack needs it for `--fields` and `tea api`. Reconsider after a live run shows `curl` alone is enough |
| 7 | Whether `watch-pr.sh` keeps its name | Keep it. It has callers and the user named it. Add `fg-wait-pr.sh` as a link only if the user wants one scheme |
| 8 | Three flags have no test yet: `fj issue edit <n> comment`, `fj milestone`, and `tea pulls create --draft` | Verify each with `--help` in PR 1 to 6, and fix the table in this note in the same PR |
