# Parallel skills: Start the project's patrols with the first session

A project can list skills that must run beside the user's work. The triage nurse and the PR
patrol are the usual two. A fresh session starts each listed skill that has no live session, as
its own session. The user types a task, and the patrols start with no other step.

## How it works

| Step | Who | What happens |
|---|---|---|
| 1 | `hooks/parallel-skills.sh` | At `SessionStart`, reads `.claude/parallel-skills.conf` |
| 2 | The hook | Prints a context note. It lists each skill that has no start stamp younger than the cooldown. It stamps nothing itself |
| 3 | Claude | On the first user message, skips each skill that already has a live session in this project. It stamps that skill |
| 4 | Claude | Starts each other skill with `start_session` with `initiation` set to `user_asked` and `context` set to `fresh` |
| 5 | Claude | After each start works, runs `parallel-skills.sh --mark "<skill line>"` to stamp that skill |
| 5a | Claude | If `start_session` is missing, fails, or gets a refusal, starts the skill as a background worker instead. See [The fallback](#the-fallback-a-background-worker) |
| 6 | Claude | Tells the user in one line which sessions or workers started. Then does the user's task |

A hook can't start a session. Only Claude can. So the hook gives the instruction, and Claude
runs it.

**Each skill gets a full session.** The session is a work chip, not a subagent and not a
subtask of the user's task. The user can open it, steer it, and stop it. It outlives the
task that started it.

## The fallback: A background worker

A session start can fail. The tool can be missing, or the harness can refuse the call. Then
Claude starts the skill as a background worker: `Agent` with `run_in_background` true and
`isolation` set to `worktree`. The brief is the same one line. Claude stamps the skill after the
worker starts. A refused `start_session` is final for that turn, so Claude doesn't retry it.

A background worker is a weaker home than a session. The user can't open or steer it. It ends
with the parent session. So the fallback is only for a start that failed.

## The list

A project that wants another list copies `templates/parallel-skills.conf` to
`.claude/parallel-skills.conf`. The conf replaces the default list. One skill for each line. Put arguments after the name. A `#` starts a comment.

```text
triage-loop interactive
pr-patrol
```

| Rule | Detail |
|---|---|
| Default list | With no conf file, the list is `triage-loop interactive` and `pr-patrol` |
| Opt-out | A conf file with no skill line starts nothing |
| One stamp for each skill | Claude writes the epoch time to `${XDG_STATE_HOME:-~/.local/state}/agent-standards/parallel-skills/<project key>/` after a start works, or after it finds a live session. The hook never writes it |
| Cooldown | The note names a skill only when its stamp is older than `PARALLEL_SKILLS_COOLDOWN` seconds. The default is 900. The sessions that a start launches see the fresh stamp, so they never fan out again |
| A failed start retries | No stamp exists, so the next session names the skill again |
| A dead patrol restarts | After the cooldown, the next session names the skill. Claude finds no live session and starts it, on the same day |
| Fresh starts only | `resume`, `clear`, and `compact` stay silent |
| Worktrees share the stamps | A linked worktree reduces to the main checkout |
| Force a start | Set `PARALLEL_SKILLS_FORCE=1`, or delete the stamps |
| No duplicates | Claude skips a skill whose session is still live, matched by the skill name in the title or branch |

## Choose the list with care

A skill on this list starts with no selection by the user. The conf file is the standing
request. Pick skills that are safe to start unattended. `pr-patrol` and `triage-loop` fit.
Don't list a skill that commits or pushes without a gate, unless the project's working
agreement mode permits it. In ask-permission mode, the skill asks for each commit and push as
usual.

## Wiring

`bin/install.sh` links `hooks/parallel-skills.sh` into `.claude/hooks/` and merges
`templates/parallel-skills.settings.json` into `.claude/settings.json`. `bin/install.sh --check`
reports a missing link or entry. The conf file is the project's own. The installer never writes it.

## Test

```bash
hooks/parallel-skills.test.sh
```
