---
name: all-good
description: Sweep the current checkout for anything uncommitted, such as staged or unstaged edits, untracked files, gitignored-but-present secrets or config, and stray stashes. Say whether to salvage each finding into a PR, discard it, or back it up somewhere durable before the checkout disappears. It prints a plain "All good" or a list worth reading. It only reads, with one exception. In a worktree, it copies a secret-shaped file that the main checkout lacks into the main checkout. It reports everything else and never acts. On a clean verdict, the calling session archives itself. A subsession does this too. The triage nurse, the clearinghouse, and a standing role of a room do not.
argument-hint: "(no arguments. Checks the current checkout: cd first to point it elsewhere)"
allowed-tools: Bash(git *), Bash(find *), Bash(ls *), Bash(stat *), Bash(du *), Bash(readlink *), Bash(cmp *), Bash(cp *), Bash(mkdir *), Read
---

This is a pre-flight and wrap-up check on **the one checkout you are sitting in**. Run it before
a session ends, before a worktree gets reaped, or before a machine gets wiped. It asks: "is
anything here about to get lost?" This is not [`ward-cleanup`](../ward-cleanup/SKILL.md).
`ward-cleanup` sweeps *other* worktrees for disk space and checks whether a branch merged. This
skill checks the checkout you are in right now, and it cares about content, not beds. Run it
standalone whenever you want the answer. It does not need a bigger workflow around it.

**Read-only, with one exception. It reports. It does not commit, discard, or stash anything.**
The human or the calling skill decides whether to act on a finding: committing it or deleting
it. That is the same rule `ward-cleanup` follows. The one exception is a secret-shaped file in a
worktree. The skill copies it into the main checkout, because a worktree gets reaped and the
main checkout stays. See [Secret files in a
worktree](#secret-files-in-a-worktree-copy-to-the-main-checkout). The skill never overwrites a
file, never deletes the worktree copy, and never prints a secret. The one step that follows a
clean verdict, [the self archive](#archive-the-session-after-a-clean-verdict), belongs to the
calling session. This skill does not take it.

## What "uncommitted" covers here

Four sources, because each one hides content a plain glance at the working tree misses:

| Source | Command | Misses it if you skip this |
|---|---|---|
| Staged/unstaged edits to tracked files | `git status --porcelain` | Nothing |
| Untracked files | `git status --porcelain` (the `??` rows) | Nothing |
| **Gitignored files that still exist on disk** | `git status --porcelain --ignored` | Plain `git status` never shows these at all. A `.gitignore`d `.env.local` is exactly where this repo's own convention says real secrets live (see the consuming project's version-control ground rules). |
| **Stashes** | `git stash list` | A stash parks uncommitted work *out of the working tree*. `git status` never shows it, and it is easy to forget you made it. |

Submodule gitlink drift (`M <submodule-path>` with no content diff) is noise, not a finding. See
`ward-cleanup`'s [dirty-but-harmless
table](../ward-cleanup/SKILL.md#what-dirty-usually-means-here-and-why-its-mostly-noise) for why:
the submodule's own commits live in its own repo, regardless of what the parent's pointer says.
Confirm with `git config -f .gitmodules --get-regexp path` before you dismiss it. Do not assume.

## Skip what needs no action

Drop these rows before you classify. A skipped row is not a finding. It does not stop `All good`.

| Skip | Test | Report |
|---|---|---|
| **A symlink whose target sits outside the checkout** | `readlink -f <path>` resolves to a path outside `git rev-parse --show-toplevel`, and the target exists | Nothing on a clean verdict. When other findings exist, add one line: `linked to the workroot: <paths>` |
| **A path the project lists as safe** | The path matches a line of `.claude/all-good-ignore` | Nothing |
| **A stash entry that names another branch** | The `git stash list` message reads `On <branch>:` or `WIP on <branch>:`, and `<branch>` is not the current branch | Nothing on a clean verdict. When other findings exist, add one line: `N stashes of other worktrees` |

A symlink already has another copy by definition. The secret rule asks for a file with no other
copy, so a resolved symlink never meets it. Check the target before you skip. A symlink with a
missing target (`readlink -f` fails, or `test -e` fails) is a finding. A symlink whose target
sits inside the checkout is a normal file for this check: classify it as usual.

### The ignore list

A consuming project can list safe paths in `.claude/all-good-ignore`. Read it with `Read` when
it exists. A missing file means an empty list.

- One glob for each line, relative to the checkout root. A trailing `/` matches a directory
  and all its content.
- A line that starts with `#` is a comment. Skip blank lines.
- Use the list for files that a worktree hook creates or copies, and for known build output.
  Example: `.claude/settings.local.json`, `docker/traefik/certs/`.
- The list never hides a tracked edit or an untracked file that git does not ignore. It only
  skips gitignored paths and paths that a hook creates. Never let a broad glob such as `*`
  hide a real secret. Name each path.

A stash that names the current branch, or names no branch, is still a finding. See [Stashes need
a liveness check](#stashes-need-a-liveness-check-not-just-a-list).

## Classify every real finding

| Category | Looks like | Verdict |
|---|---|---|
| **Gitlink drift** | `M <submodule-path>`, no non-submodule content | Noise. Do not list it as a finding. |
| **Regenerable artifact** | Build output, a cache, a lockfile-derived directory a `.gitignore` rule already names as generated | Safe to discard. Name it in the report, do not dwell on it. |
| **Real work, untracked or uncommitted** | A code, doc, or test edit, or a new file that looks like part of the task | **Salvage.** Recommend committing it to the current branch if it belongs to this task. Recommend its own branch first if it does not. See `VCS.md`'s *before you commit* rule: "the diff is the task and nothing else." |
| **Secret- or config-shaped, only on this disk** | `.env.local`, a key or cert, a token file, or anything matching the patterns below | **Protect, do not commit.** It should never reach git. That is why git ignores it or does not track it in the first place. In a worktree, compare it with the main checkout and copy it there by default. See [Secret files in a worktree](#secret-files-in-a-worktree-copy-to-the-main-checkout). In the main checkout itself, it has no other copy. Flag it by name and path only. Recommend that the user copy it somewhere durable (a password manager, the org's own credential store, an encrypted backup). Never print its contents. |
| **A stash entry** | `git stash list` output | See below. This repo shares its stash stack across every worktree of it, so "is this even yours" is part of the classification. |

**Secret/config pattern list.** This is a starting point, not a full list. Use judgment on
anything else that looks credential-shaped:

```text
.env.local .env.*.local *.pem *.key id_rsa* id_ed25519* *.pfx *.p12
*credentials* *secret* .npmrc .pypirc .netrc kubeconfig terraform.tfstate* *.tfvars
```

Exclude anything already **tracked** in git. A tracked `.env.test`, `.env.example`, or
`.env.dist` is a committed dev-default template, not a secret at risk (see the consuming
project's own ground rules on where real secrets belong). Also exclude anything the project's
own docs name as a generated file. The risk this category exists for is narrow: a file that (a)
has no git tracking or has a gitignore rule, **and** (b) has no copy anywhere except this disk.

**Never `cat`, `Read`, or otherwise surface a suspected secret file's contents in the report.**
Name the path and the pattern that matched. That is enough to let a human decide. Printing the
value defeats the entire point of flagging it.

### Secret files in a worktree: Copy to the main checkout

A worktree is temporary. The main checkout stays. Find the main checkout: it is the first
`worktree` path in `git worktree list --porcelain`. When that path equals
`git rev-parse --show-toplevel`, you are in the main checkout. Skip this section and use the
Protect row as written.

For each secret-shaped file that git ignores or does not track in the worktree, compare it with the
same relative path in the main checkout. Use `cmp -s`, which prints nothing.

| Main checkout | Action | Report |
|---|---|---|
| Has the same bytes | None | Nothing. It is not a finding. |
| Has no such file | Make the parent directory if it is missing. Copy the file with `cp -p`. | A `Protect` row that says `copied to main` |
| Has a different file | Never overwrite it. Copy the worktree file beside it as `<name>.from-worktree`. Overwrite an earlier `.from-worktree` file only if `cmp -s` shows the same bytes. | A `Protect` row that says `differs from main: copied as <name>.from-worktree`. The user merges the two files. |

Rules for the copy:

- Never print a file's contents or a diff of it. `cmp -s` and its exit code are the only
  comparison.
- Copy a file once. Never delete the worktree copy.
- If the copy fails, or the main checkout path has no write access, the file stays a plain
  `Protect` finding with no copy made.
- The copy lands in the main checkout's working tree. The main checkout's `.gitignore` must
  cover the new path. Check with `git -C <main> check-ignore -q <path>`. If it does not, do not
  copy. Report the file as `Protect`, and say the main checkout would track it.
- A `.from-worktree` file is a leftover until the user merges it. Name it in the report.

### Stashes need a liveness check, not just a list

The stash stack is per-repository. The main checkout and every worktree of it share the same
stack. A stash you did not make can show up here. Dropping someone else's stash is exactly the
kind of loss this skill exists to prevent. For each entry:

- Read the message (`git stash list`) for a tag or hint of which worktree or session made it.
- Run `git stash show -p <ref>` to see what it actually touches. Small and clearly related to
  the current branch's task is a different finding from something large and unrelated.
- If it is unclear whether it is yours, **say so and leave it.** Recommend `git stash apply <sha>`
  (never `pop`) only after you confirm its owner.
- An old stash with no obvious owner and no link to any current work is still not yours to drop.
  Report its age and a summary of its contents, and let a human decide.

## Output

**Nothing found (after discarding gitlink drift and the rows in [Skip what needs no
action](#skip-what-needs-no-action)): print exactly `All good`.** Use one line,
nothing else. That is the answer the whole skill exists to produce.

**Anything else: a short table, one row per finding, grouped by verdict** (salvage / protect /
discard / stash-needs-owner):

```markdown
| Verdict | What | Where | Why it matters |
|---|---|---|---|
| Salvage | Uncommitted edit to UserRepository.php | app/src/Repository/ | Looks like part of this task, not yet committed |
| Protect | .env.local | repo root | Untracked, matches a secret pattern. Copied to main, so it now has another copy |
| Protect | services/terraform.tfvars | services/ | Differs from main. Copied as terraform.tfvars.from-worktree. Merge by hand |
| Discard | var/cache/ | app/var/cache | Matches a "generated" gitignore rule |
| Stash? | stash@{0} "wip-foo" | — | 3 days old, no owner tag — confirm before touching |
```

Close with one line per non-"All good" row on what you would do next if asked to act. This skill
stops at reporting, but the reader should not have to re-derive the obvious next step.

## Archive the session after a clean verdict

**A clean verdict leads to a self archive, with no question.** The verdict is clean when all
four hold. The output is `All good`. No question waits on the user. The session has nothing to
save. No pull request of its own still needs a watch. That means one of two things. The PR
patrol replied `TAKEN` for it. Or `vcs pr status` says `merged` or `closed`, the session checked
the linked issue, and it saw the run on `main` end. See [Hand it to the
patrol](../../docs/Topics/VCS.md#hand-it-to-the-patrol-then-archive), which also names the cases
that need no hand-over. The calling session then archives itself. It calls `mcp__ccd_session_mgmt__archive_session`
with `session_id: "self"`. The user decided this on 2026-10-04.

**The skill stays read-only. The step belongs to the session that called it.** The skill never
calls the archive tool. It prints the verdict. The calling session reads the verdict and takes
the step. Any other result, such as a finding or a waiting question, keeps the session open.

**The triage nurse never archives itself.** The nurse is a session that started with
`/triage-loop`, or one that has a triage-loop timer (`CronList` shows it). The nurse skips this
step. Nothing archives the nurse. It keeps the bed table and the timer. The `/triage-loop` skill
has the rule for a nurse that archives another session. See [Archiving a finished
session](../triage-loop/SKILL.md#archiving-a-finished-session).

### Subsessions: Archive on a clean verdict

A subsession is a session that another session started with `start_session`. The clearinghouse
of a `/dev-session` room and the triage nurse start them. A subsession ends at a clean
verdict, so it archives itself. It asks no one, and it does not wait for its parent.

- Tell a subsession by its brief. The first message came from a parent session, not from the
  user. When you can not tell, `mcp__ccd_session_mgmt__get_session` with `session_id: "self"`
  shows the parent link.
- The test is the same: `All good`, no waiting question, nothing to save. A finding keeps the
  subsession open. It fixes the finding, or reports it to its parent.
- A standing role never archives itself: the lead, the patrol, the merge queue, the janitor, or
  a custom role of the room file. Its work does not end. See [the dev-session skill](../dev-session/SKILL.md).
- The parent never archives a subsession on the child's behalf at a clean verdict. The child
  does it, once, as its last step. The one exception is the
  [`/dev-janitor`](../dev-janitor/SKILL.md), for a child that stopped and did not.

| Session | On a clean verdict |
|---|---|
| A treating session, interactive | Archives itself, with no question, after the other tests in the triage-loop skill hold |
| A subsession, started by another session | Archives itself, with no question. See [Subsessions](#subsessions-archive-on-a-clean-verdict) |
| A plain session that ran `/all-good` | Archives itself, with no question |
| The clearinghouse of a `/dev-session` room | Skips the step. It never archives itself |
| The triage nurse | Skips the step. It never archives itself |
| A background worker | Has no session to archive. It ends when it returns |

## What this is not

- **Not a multi-worktree sweep.** `ward-cleanup` covers every worktree on the machine and cares
  about disk and beds. This covers the one checkout you are in and cares about content.
- **Not a secret-rotation or backup tool.** In the main checkout, it says a secret exists only
  here, and that someone should back it up somewhere durable. In a worktree, it copies the
  secret into the main checkout and goes no further. It does not rotate it, upload it, overwrite
  a main copy, or open any vault itself.
- **Not an autocommitter.** Even in a repo running [PR
  mode](../../docs/Topics/VCS.md#working-agreement-mode), "salvage this" is a recommendation
  here, not an action this skill takes on its own.

## Cookbook

| Task | Command |
|---|---|
| Tracked edits + untracked files | `git status --porcelain` |
| Include gitignored-but-present files | `git status --porcelain --ignored` |
| Check whether a dirty path is a submodule gitlink | `git config -f .gitmodules --get-regexp path` |
| List stashes | `git stash list` |
| Show what a stash actually touches | `git stash show -p <ref>` |
| Apply a specific stash without touching others | `git stash apply <sha>` (never bare `pop`) |
| Find secret-shaped files even if gitignored | `find . -maxdepth 6 \( -iname '.env.local' -o -iname '*.pem' -o -iname '*.key' -o -iname 'id_rsa*' -o -iname '*credentials*' \) -not -path '*/vendor/*' -not -path '*/node_modules/*'` |
| Check whether git tracks that file (so it is a template, not a risk) | `git ls-files --error-unmatch <path>` (exit 0 means git tracks it) |
