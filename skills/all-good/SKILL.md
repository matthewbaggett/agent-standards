---
name: all-good
description: Sweep the current checkout for anything uncommitted — staged/unstaged edits, untracked files, gitignored-but-present secrets or config, and stray stashes — and say for each whether it should be salvaged into a PR, is safe to discard, or needs to be backed up somewhere durable before this checkout can be lost. Exits with a plain "All good" or a list worth reading. Read-only — it reports, never acts.
argument-hint: "(no arguments — checks the current checkout. cd first to point it elsewhere)"
allowed-tools: Bash(git *), Bash(find *), Bash(ls *), Bash(stat *), Bash(du *), Read
---

A pre-flight/wrap-up check on **the one checkout you're sitting in** — before a session ends,
before a worktree gets reaped, before a machine gets wiped, ask "is anything here about to be
silently lost?" This is not [`ward-cleanup`](../ward-cleanup/SKILL.md), which sweeps *other*
worktrees for disk space and cares whether a branch is merged — this checks the checkout you're
in right now, and cares about content, not beds. Run it standalone whenever you want the
answer. Nothing here requires being inside a bigger workflow.

**Read-only. It reports. It does not commit, discard, stash, or back anything up itself.**
Deciding to act on a finding — committing it, deleting it, copying a secret somewhere safe — is
for the human or the calling skill, same as `ward-cleanup`'s own rule.

## What "uncommitted" covers here

Four sources, because each one hides content a plain glance at the working tree misses:

| Source | Command | Misses it if you skip this |
|---|---|---|
| Staged/unstaged edits to tracked files | `git status --porcelain` | — |
| Untracked files | `git status --porcelain` (the `??` rows) | — |
| **Gitignored files that still exist on disk** | `git status --porcelain --ignored` | Plain `git status` never shows these at all — and a `.gitignore`d `.env.local` is exactly where this repo's own convention says real secrets live (see the consuming project's VCS ground rules) |
| **Stashes** | `git stash list` | A stash is uncommitted work parked *out of the working tree* — invisible to `git status` entirely, and easy to forget you made |

Submodule gitlink drift (`M <submodule-path>` with no content diff) is noise, not a finding —
see `ward-cleanup`'s [dirty-but-harmless
table](../ward-cleanup/SKILL.md#what-dirty-usually-means-here-and-why-its-mostly-noise) for why:
the submodule's own commits live in its own repo regardless of what the parent's pointer says.
Confirm with `git config -f .gitmodules --get-regexp path` before dismissing it, don't assume.

## Classify every real finding

| Category | Looks like | Verdict |
|---|---|---|
| **Gitlink drift** | `M <submodule-path>`, no non-submodule content | Noise. Don't list it as a finding. |
| **Regenerable artifact** | Build output, a cache, a lockfile-derived directory a `.gitignore` rule already names as generated | Safe to discard. Name it in the report, don't dwell on it. |
| **Real work, untracked or uncommitted** | A code/doc/test edit, a new file that looks like part of the task | **Salvage.** Recommend committing it — to the current branch if it belongs to this task, to its own branch first if it doesn't (VCS.md's *before you commit*: "the diff is the task and nothing else"). |
| **Secret- or config-shaped, only on this disk** | `.env.local`, a key/cert, a token file, anything matching the patterns below | **Protect, don't commit.** It should never reach git (that's why it's ignored/untracked in the first place) — but it also has no other copy. Flag it by name and path only. Never print its contents. Recommend the user copies it somewhere durable (a password manager, the org's own credential store, an encrypted backup) before this checkout can be removed or the disk lost. |
| **A stash entry** | `git stash list` output | See below — this repo's stash stack is shared across every worktree of it, so "is this even yours" is part of the classification. |

**Secret/config pattern list — a starting point, not exhaustive. Use judgement on anything else
that looks credential-shaped:**

```text
.env.local .env.*.local *.pem *.key id_rsa* id_ed25519* *.pfx *.p12
*credentials* *secret* .npmrc .pypirc .netrc kubeconfig terraform.tfstate* *.tfvars
```

Exclude anything already **tracked** in git (a tracked `.env.test`/`.env.example`/`.env.dist` is
a committed dev-default template, not an at-risk secret — see the consuming project's own
ground rules on where real secrets belong) and anything the project's own docs name as a
generated file. The risk this category exists for is narrow and specific: a file that (a) is
untracked or gitignored, **and** (b) has no copy anywhere except this disk.

**Never `cat`, `Read`, or otherwise surface a suspected secret file's contents in the report.**
Naming the path and pattern that matched is enough to let a human decide. Printing the value
defeats the entire point of flagging it.

### Stashes need a liveness check, not just a list

The stash stack is per-repository, shared by the main checkout and every worktree of it — a
stash you didn't make can show up here, and dropping someone else's is exactly the kind of loss
this skill exists to prevent. For each entry:

- Read the message (`git stash list`) for a tag or hint of which worktree/session made it.
- `git stash show -p <ref>` to see what it actually touches — small and clearly related to the
  current branch's task is a different finding from something large and unrelated.
- If it's unclear whether it's yours, **say so and leave it** — recommend `git stash apply
  <sha>` (never `pop`) once its owner is confirmed, not before.
- An old stash with no obvious owner and no relation to any current work is still not yours to
  drop — report its age and contents summary, and let a human decide.

## Output

**Nothing found (after discarding gitlink drift): print exactly `All good`.** One line, nothing
else — that is the answer the whole skill exists to produce quickly.

**Anything else: a short table, one row per finding, grouped by verdict** (salvage / protect /
discard / stash-needs-owner):

```markdown
| Verdict | What | Where | Why it matters |
|---|---|---|---|
| Salvage | Uncommitted edit to UserRepository.php | app/src/Repository/ | Looks like part of this task, not yet committed |
| Protect | .env.local | repo root | Untracked, matches a secret pattern, no other copy |
| Discard | var/cache/ | app/var/cache | Matches a "generated" gitignore rule |
| Stash? | stash@{0} "wip-foo" | — | 3 days old, no owner tag — confirm before touching |
```

Close with one line per non-"All good" row on what you'd do next if asked to act — this skill
stops at reporting, but the reader shouldn't have to re-derive the obvious next step.

## What this is not

- **Not a multi-worktree sweep.** `ward-cleanup` covers every worktree on the machine and cares
  about disk/beds. This covers the one checkout you're in and cares about content.
- **Not a secret-rotation or backup tool.** It says a secret exists only here and should be
  backed up somewhere durable — it does not copy it, upload it, or open any vault itself.
- **Not an autocommitter.** Even in a repo running [PR
  mode](../../docs/Topics/VCS.md#working-agreement-mode), "salvage this" is a recommendation
  here, not an action this skill takes on its own.

## Cookbook

| Task | Command |
|---|---|
| Tracked edits + untracked files | `git status --porcelain` |
| Include gitignored-but-present files | `git status --porcelain --ignored` |
| Is a dirty path a submodule gitlink? | `git config -f .gitmodules --get-regexp path` |
| List stashes | `git stash list` |
| What a stash actually touches | `git stash show -p <ref>` |
| Apply a specific stash without touching others | `git stash apply <sha>` (never bare `pop`) |
| Find secret-shaped files even if gitignored | `find . -maxdepth 6 \( -iname '.env.local' -o -iname '*.pem' -o -iname '*.key' -o -iname 'id_rsa*' -o -iname '*credentials*' \) -not -path '*/vendor/*' -not -path '*/node_modules/*'` |
| Is that file tracked (so it's a template, not a risk)? | `git ls-files --error-unmatch <path>` — exit 0 = tracked |
