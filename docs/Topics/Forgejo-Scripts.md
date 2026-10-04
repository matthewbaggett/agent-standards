# Forgejo scripts: Ask the tracker through a script

A skill asks the Forgejo tracker a question through a script. It never names `fj`, `tea`, or
`curl`. Each script picks the tool, cleans the output, and says which tool it used.

The [design note](../Plans/forgejo-script-pack.md) holds the full list of scripts and the
build order. This page lists the scripts that exist now. It grows with each pull request of
the build order. Issue [#165](https://git.grey.ooo/Grey.ooo/agent-standards/issues/165) tracks
the work.

## Ground rules

| Rule | Detail |
|---|---|
| Tool order | `fj`, then `tea`, then `curl --netrc`. A script uses the first tool that exists on the machine, has a login for the host, and covers every column the script prints |
| Coverage decides | If `fj` can't print a column, the script skips `fj` for that call. `fj` reads no commit statuses, so `forgejo-statuses.sh` starts with `tea` |
| Raw API calls | `tea api` and `curl` share one helper, `forgejo_api`. It tries `tea api`, then `curl --netrc` |
| Login check | `fj auth list` and `tea login list` must name the host. `curl` needs only the binary. A public repo needs no login, and `--netrc` sends one when `~/.netrc` has it |
| The tool line | The script prints `forgejo: tool=fj`, `forgejo: tool=tea`, or `forgejo: tool=curl` on stderr when it ends |
| Force a tool | `FORGEJO_TOOL=fj`, `tea`, or `curl`. A forced tool that can't do the job exits 69. A forced tool that fails doesn't fall back |
| Find the repo | From `git remote get-url origin`. `--repo owner/name` overrides the repo. The host always comes from the remote |
| Output | Plain text. Tab-separated. One row on each line. No header. A skill reads a column by position |
| Clean text | No terminal colour code, no U+2068, no U+2069, and no `STYLE()` text. One function, `forgejo_clean`, strips all three. A tab or a newline inside a field becomes a space |
| Messages | Messages and the tool line go to stderr. Stdout holds data only |
| Exit codes | 0 ok. 1 the call failed or the item isn't found. 64 usage error. 65 the prose lint found a problem. 69 no usable tool, or the linter can't run |
| Lint | A script that sends text lints it first and sends nothing on a finding. See [Text you send](#text-you-send) |

## Which script to call

| Task | Script |
|---|---|
| Read the state of each CI check on one commit | `forgejo-statuses.sh` |
| Create, retitle, label, close, or comment on an issue. Give an issue a milestone | `forgejo-issue.sh` |
| Create, edit, mark ready, mark draft, close, merge, or comment on a pull request | `forgejo-pr.sh` |
| List the comments of an issue with their ids. Edit or delete a comment by id. Release a claim comment | `forgejo-comment.sh` |
| List the labels of the repo with their ids and colours. Make a label. Rename a label | `forgejo-label.sh` |
| List the milestones of the repo with their progress. View one. Make a milestone | `forgejo-milestone.sh` |
| Log time on an issue. List the time entries. Total the time of an issue, or your own time | `forgejo-time.sh` |

The design note lists the scripts that come next, such as `forgejo-pr-status.sh` and
`forgejo-ci-runs.sh`. Don't name a script that isn't in this table.

## One entry for each script

### `forgejo-statuses.sh`

**Answers:** The state of each CI check on one commit.

**Call:**

```bash
forgejo-statuses.sh <sha> [--latest] [--repo owner/name]
```

**Output:** Three columns, tab-separated.

| Column | Value |
|---|---|
| 1 `context` | The check name, such as `CI / Prose lint baseline (push)` |
| 2 `state` | `success`, `pending`, `failure`, `error`, or `warning` |
| 3 `target-url` | A full web address. Forgejo gives a path. The script adds the host. Empty when the check has none |

The API lists every status ever posted for the commit, newest first. A re-run adds a row. With
`--latest`, the script keeps the newest row for each context and sorts by context. The script
reads every page of the list.

**Use it when:** You need to know which checks passed, which failed, and which still run, for
a commit sha. For a whole pull request, wait for `forgejo-pr-status.sh`, which a later pull
request adds.

### `forgejo-issue.sh`

**Answers:** Change one issue, or open a new one. The verb is the first argument.

**Call:**

```bash
forgejo-issue.sh create <title> --body-file <file> [--repo owner/name]
forgejo-issue.sh edit <n> [--title <title>] [--milestone <title|id|none>] [--repo owner/name]
forgejo-issue.sh label <n> [--add <label>]... [--rm <label>]... [--repo owner/name]
forgejo-issue.sh close <n> [--repo owner/name]
forgejo-issue.sh comment <n> --body-file <file> [--repo owner/name]
```

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `create` | `index`, then `url` |
| `comment` | `comment-id`, then `url`. A claim release needs the id |
| `edit`, `label`, `close` | `ok` |

**Tools:** The script picks the first tool that covers the whole call.

| Verb | Order |
|---|---|
| `create`, `label`, `close`, and `edit` with `--title` only | `fj`, `tea`, `curl` |
| `edit` with `--milestone` | `tea`, `curl`. `fj` has no milestone command |
| `comment` | `tea`, `curl`. `fj issue comment` prints no comment id |

For a write, `tea` and `curl` mean the raw API. `fj` acts only on the repo of the origin
remote. So `--repo` for another repo skips `fj`. A write makes one attempt. It never falls back
to another tool, because a retry could post twice. `curl` writes need a `~/.netrc` login.

`--milestone` takes a title, a numeric id, or `none` to clear it. `label` finds each name first.
A name that doesn't exist exits 1 and changes nothing. `fj` exits 0 for a missing label, so the
script reads its text and fails when it says the label doesn't exist.

**Use it when:** You open, retitle, label, close, or comment on an issue.

### `forgejo-pr.sh`

**Answers:** Change one pull request, or open a new one. The verb is the first argument.

**Call:**

```bash
forgejo-pr.sh create <title> --body-file <file> [--base <branch>] [--head <branch>] [--draft] [--repo owner/name]
forgejo-pr.sh edit <n> [--title <title>] [--body-file <file>] [--repo owner/name]
forgejo-pr.sh ready <n> [--repo owner/name]
forgejo-pr.sh draft <n> [--repo owner/name]
forgejo-pr.sh close <n> [--repo owner/name]
forgejo-pr.sh merge <n> [--method merge|rebase|rebase-merge|squash] [--delete-branch] [--repo owner/name]
forgejo-pr.sh comment <n> --body-file <file> [--repo owner/name]
```

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `create` | `index`, then `url` |
| `comment` | `comment-id`, then `url` |
| `edit`, `ready`, `draft`, `close`, `merge` | `ok` |

**Tools:** The script picks the first tool that covers the whole call.

| Verb | Order |
|---|---|
| `create`, `close`, `merge`, and `edit` with `--title` only | `fj`, `tea`, `curl` |
| `edit` with `--body-file` | `tea`, `curl`. `fj pr edit body` takes the text on the command line |
| `ready`, `draft` | `tea`, `curl`. The call reads the title first, then writes it |
| `comment` | `tea`, `curl`. `fj pr comment` prints no comment id |

A draft is a title that starts with `WIP:` and a space. `fj` has no draft flag. `tea` has `--draft`, but
the script writes the prefix itself for every tool. `ready` removes a `WIP:` or `[WIP]` prefix
and `draft` adds `WIP:`. Either one on a pull request already in that state changes nothing.
`create` defaults `--head` to the current branch and `--base` to the default branch of the repo.
`merge` defaults `--method` to `merge`. For `tea` and `curl`, `merge` reads the pull request back
and prints `ok` only when `merged` is true. For a write, `tea` and `curl` mean the raw API. A write
makes one attempt and never falls back to another tool.

**Use it when:** You open, edit, promote, close, merge, or comment on a pull request.

### `forgejo-label.sh`

**Answers:** Which labels the repo has, and how to make or rename one. The verb is the first
argument. To put a label on an issue, call `forgejo-issue.sh label`.

**Call:**

```bash
forgejo-label.sh list [--repo owner/name]
forgejo-label.sh create <name> <color> [--desc <text>] [--repo owner/name]
forgejo-label.sh rename <id> <name> [--repo owner/name]
```

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `list` | One row for each label. Columns: `id`, `name`, `color`, `description`. The color is six hex digits with no leading `#`. The description is empty when the label has none |
| `create`, `rename` | `ok` |

**Tools:** `tea`, then `curl`, for every verb. Only the raw API covers it. `fj repo labels view`
shows the colour only as a background colour code, and the clean step strips that code. So the
script never uses `fj`, and `FORGEJO_TOOL=fj` exits 69. A write makes one attempt. It never
falls back to another tool. `curl` writes need a `~/.netrc` login.

`create` takes the color with or without a leading `#`. The server accepts a second label with
the same name. So `create` reads the list first and exits 1 when the name exists.

`create` lints the description before any tool runs. A finding exits 65 and sends nothing. A
linter that can't run exits 69. The script doesn't lint a label name, because a name is a tag,
not prose. So `create` and `rename` send a name such as `⏳in-progress`, which the readability
checks of the linter reject. No flag or variable turns the lint off for a description. `list`
sends no text.

**Use it when:** You look up a label id or colour, make a label that a repo lacks, such as
`⏳in-progress`, or rename one.

### `forgejo-comment.sh`

**Answers:** Which comments an issue has, and how to fix or remove one by its id. The verb is the
first argument. It works for a pull request too, because Forgejo stores a pull request as an
issue.

**Call:**

```bash
forgejo-comment.sh list <n> [--repo owner/name]
forgejo-comment.sh edit <comment-id> --body-file <file> [--repo owner/name]
forgejo-comment.sh delete <comment-id> [--repo owner/name]
```

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `list` | One row for each comment, oldest first. Columns: `comment-id`, `user`, `created`, `body`. The body fits on one line. Each newline becomes the two characters `\n`. Each tab becomes a space |
| `edit`, `delete` | `ok` |

**Tools:** `tea`, then `curl`, for every verb. Only the raw API covers it. `fj` prints no comment
id, and `fj issue edit <n> comment` takes the position of the comment, not its id. So this
script never uses `fj`, and `FORGEJO_TOOL=fj` exits 69. A write makes one attempt. It never falls
back to another tool. `curl` writes need a `~/.netrc` login.

The list comes from one request. The server ignores `limit` and `page` for this call. It
returns every comment at once.

`edit` lints its text before any tool runs. A finding exits 65 and sends nothing. A linter that
can't run exits 69. A comment of one exact claim line skips the lint. See [The claim line](#the-claim-line). `list` and `delete` send no text.

**Use it when:** You need a comment id, you fix a comment, or you release a claim comment.

### `forgejo-milestone.sh`

**Answers:** Which milestones the repo has, how far each one is, and how to make one. The verb is
the first argument. To put an issue in a milestone, call `forgejo-issue.sh edit --milestone`.

**Call:**

```bash
forgejo-milestone.sh list [--state open|closed|all] [--repo owner/name]
forgejo-milestone.sh view <id|title> [--repo owner/name]
forgejo-milestone.sh create <title> [--due YYYY-MM-DD] [--desc <text>] [--repo owner/name]
```

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `list` | One row for each milestone. Columns: `id`, `title`, `state`, `open`, `closed`, `due`. `open` and `closed` count issues. `due` is `YYYY-MM-DD`, or empty. The default state is `open` |
| `view` | One row with the same six columns, then `description`. The description fits on one line. Each newline becomes the two characters `\n`. It finds a closed milestone too |
| `create` | `ok` |

**Tools:** `tea`, then `curl`, for every verb. Only the raw API covers it. `fj` has no milestone
command, so `FORGEJO_TOOL=fj` exits 69. A write makes one attempt. It never falls back to
another tool. `curl` writes need a `~/.netrc` login.

The server accepts a second milestone with the same title. So `create` reads the list first and
exits 1 when the title exists.

`create` lints the title and the description before any tool runs. A finding exits 65 and sends
nothing. A linter that can't run exits 69. `list` and `view` send no text.

**Use it when:** You look up a milestone id or its progress, or you make a milestone that a repo
lacks.

### `forgejo-time.sh`

**Answers:** How much time an issue has logged, and how to log more. The verb is the first
argument. It replaces `tea times add`, `tea times list '#<n>' --total`, and the `--mine` total.

**Call:**

```bash
forgejo-time.sh add <n> <duration> [--repo owner/name]
forgejo-time.sh list [<n>] [--mine] [--repo owner/name]
forgejo-time.sh total [<n>] [--mine] [--repo owner/name]
```

A duration is hours, minutes, and seconds, each optional, in that order. For example `1h25m`,
`90m`, `45s`, or `2h5m30s`.

**Output:** Tab-separated, no header.

| Verb | Output |
|---|---|
| `add` | `ok`, the new total of the issue in seconds, and that total as `h-m-s`, such as `1h31m0s` |
| `list` | One row for each entry. Columns: `time-id`, `user`, `seconds`, `created`, `issue`. `issue` is the issue number |
| `total` | One row: `seconds`, then `h-m-s` |

With an issue number, `list` and `total` cover that issue. Without one, they cover the whole
repo. `--mine` keeps only the entries of the logged-in user. It covers one repo. The `--mine`
total of `tea` spans repos.

**Tools:** `tea`, then `curl`, for every verb. Only the raw API covers it. `fj` has no time
tracking, so `FORGEJO_TOOL=fj` exits 69. The time endpoints need a login even on a public repo,
so `curl` needs a `~/.netrc` line for a read too. A write makes one attempt. It never falls back
to another tool, because a retry could log the time twice. If the write works but the read of the
new total fails, `add` prints `ok`, warns on stderr, and exits 0. The server holds the time.

This script sends no prose, only a number of seconds. So it has no lint step.

**Use it when:** You log the minutes of a task, confirm what an issue holds, or total your own
time in the repo.

## Text you send

Every script that sends text takes it as `--body-file <path>`. Never pass a body on the
command line. A title is the one text that the command line holds. Keep it to one line.

**The script lints every text it sends.** Before any tool runs, the script runs the ASD-STE100
prose lint on the title, the body, and the comment. The guard lints the same text again.

| Rule | Detail |
|---|---|
| Read once | The script copies the body file once, lints the copy, and sends the copy. A change to the file after the lint can't reach the tracker |
| A finding | The script prints the findings on stderr, sends nothing, and exits 65 |
| A broken linter | A linter that lacks the file, lacks the executable bit, or exits with an error sends nothing and exits 69 |
| The linter path | `tools/vale/lint-prose.sh`, found from the folder of `forgejo-lib.sh`. `PATH` can't swap it |
| No off switch | No flag and no variable turns the lint off. Fix the text, or fix the linter install |
| A claim line | A comment of one exact claim line skips the lint. Every other comment gets the full lint. See [The claim line](#the-claim-line) |

### The claim line

A claim line is four `key=value` fields, not a sentence. The readability checks of the linter fail
it every time. So `forgejo-issue.sh comment`, `forgejo-pr.sh comment`, and `forgejo-comment.sh
edit` send it without the lint. The check sits in one place, `forgejo_lint_comment` in
`forgejo-lib.sh`. The text must match this shape, in the version control page, [Version Control System](VCS.md#the-claim-line):

```text
⏳ claim host=<h> session=<s> pid=<p> since=<t>
```

| Rule | Detail |
|---|---|
| One line | The text is one line. One newline at the end is fine. A blank line, a second line, or a carriage return sends the whole text to the lint |
| Exact fields | The four fields appear in this order, each with one space before it. Each value is one token of letters, digits, and `. _ : ? -` |
| Nothing else | No text before the line, none after it, and no leading or trailing space. A fifth field fails the test |
| Any miss | The whole text goes to the full lint. A finding exits 65. A missing or broken linter exits 69 |
| Comments only | An issue body, a pull request body, and a title never skip the lint, even when the text is a claim line |
| No off switch | No flag and no variable turns the exemption on or changes the shape |

When the guard lints a script call, it must skip the same exact shape. Other tools that lint a claim line must also skip it.

## Add a script

1. Find the task in [Which script to call](#which-script-to-call). If a script does it, call
   the script.
2. Never write `fj`, `tea`, `tea api`, or `curl` for the tracker in a skill or a doc. Name the
   script.
3. If no script does the task, don't write a one-off line. File an issue to add a
   script. Then use the new script.
4. Put `Bash(forgejo-*)` and `Bash(watch-pr.sh *)` in the skill's `allowed-tools`. Drop
   `Bash(tea *)` and `Bash(fj *)` when no other line needs them.

To write a script:

| Step | Detail |
|---|---|
| Place it | `tools/forgejo/forgejo-<noun>[-<question>].sh`, with the executable bit set |
| Source the library | `. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/forgejo-lib.sh"` |
| Use the helpers | `forgejo_resolve_repo`, `forgejo_pick` or `forgejo_api`, `forgejo_clean`, `forgejo_tool_line`. A script that sends text also calls `forgejo_stage_body`, then `forgejo_lint_file` or `forgejo_lint_title` before any tool call. A verb that sends a comment calls `forgejo_lint_comment` in place of `forgejo_lint_file`. Copy the order from `forgejo-pr.sh` |
| Test it | `tools/forgejo/forgejo-<name>.test.sh`. Source `forgejo-test-lib.sh`. It stubs `fj`, `tea`, and `curl` on `PATH`. Cover each tool, the forced tool, a failed call, clean output, and usage errors. Copy `forgejo-statuses.test.sh` |
| Wire the test | Add a `run:` line to the `forgejo-scripts` job in `.github/workflows/ci.yml` |
| Link it | Add the path to `BINS` in `bin/install.sh`. The installer links it into a project's `bin/`. The library gets no link |
| Document it | Add a row to [Which script to call](#which-script-to-call) and an entry with the four fixed lines |
| Run it live | Run it on `git.grey.ooo` with each tool that applies. Force each with `FORGEJO_TOOL`. Record the result in the pull request |
