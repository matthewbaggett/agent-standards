# Workflow failure issues: Make a failed unattended run visible

**A scheduled or unattended workflow that fails must open an issue.** On this Forgejo, a failed
scheduled run notifies nobody. Only the Actions tab shows it. The nightly security sweep in
`stuff.grey.ooo` failed on most nights for six weeks before anyone saw it.

The `notify-on-failure` action does this job. Add it to each workflow that runs with nobody
watching: a `schedule` trigger, a nightly scan, a deploy check.

## What it does

| Result | Action on the tracker |
|---|---|
| `failure`, no open issue | Opens an issue with the `ci-failure` label. The body holds the run link, the commit, and the summary |
| `failure`, open issue | Adds a comment to that issue. It never opens a second one |
| `success`, open issue | Adds a comment that links the passing run, then closes the issue |
| `success`, no open issue | Nothing |
| `cancelled`, `skipped` | Nothing |

It finds the issue by its label and its exact title, `Workflow failing: <workflow name>`. Don't
rename the issue. Don't remove the label. If you do either, the next failure opens a new issue.
The action creates the label on the first failure if the repo doesn't have it.

A failure after the issue closes opens a new issue. Each outage gets its own issue.

| Part | Path |
|---|---|
| Composite action | `actions/notify-on-failure/action.yml` |
| Script | `tools/forgejo/notify-on-failure.sh`. It uses only `bash`, `curl` and `jq`. It doesn't need `tea` or `gh` |
| Test table | `tools/forgejo/notify-on-failure.test.sh`. It uses a stub `curl` |

## Add it to a workflow

Add a last step to the job that can fail. Set it to `if: always()`. The checkout must get the
submodule, because the action lives in it.

```yaml
jobs:
  sweep:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      issues: write
    steps:
      - uses: actions/checkout@v7
        with:
          submodules: true
      # ... the steps that scan, and write what they find to findings.txt ...
      - name: Report the result to the tracker
        if: ${{ always() }}
        uses: ./.claude/agent-standards/actions/notify-on-failure
        with:
          result: ${{ job.status }}
          summary-file: findings.txt
```

| Input | Default | Use |
|---|---|---|
| `result` | none, required | `${{ job.status }}` in the same job |
| `summary-file` | empty | A file whose text goes in a failure report. The action cuts it at 30000 characters |
| `summary` | empty | The same, as a string. `summary-file` wins when you set both |
| `key` | the workflow name | The name that keeps two workflows' issues apart. Set it when one workflow has two jobs that each report |
| `label` | `ci-failure` | The label that marks these issues |
| `token` | `${{ github.token }}` | A token with issue write on the repo. Name a secret here only if the default token can't write issues |

The summary goes only into a failure report. A passing run's comment never shows it.

## Rules that the tests found

**Report from inside the failing job, not from a later job.** This Forgejo drops every output
of a job that failed. A later job with `needs: [sweep]` sees an empty `needs.sweep.outputs`, so
it can't show the findings. The same-job step reads the findings file directly.

A same-job step has one gap. It doesn't run when the job fails before its first step, for
example when the runner can't pull the container image. If that gap matters, add a second job
with `needs: [sweep]`, `if: ${{ always() }}` and `result: ${{ needs.sweep.result }}`. Give it
no summary, and set `key` to a different name, so the two reports don't share one issue.

**Checkout needs `submodules: true`.** Without it, the `.claude/agent-standards` directory is
empty, and the `uses:` step fails because it can't find the action. The submodule is public, so the
checkout needs no extra token.

**The default token can write issues.** On Forgejo 16.0.5, `github.token` creates labels and
issues, adds comments, and closes issues. That holds for a `schedule` run and for a
`workflow_dispatch` run. Forgejo 16.0.5 ignores the `permissions:` block. Declare
`issues: write` anyway. A server that enforces the block then still gives the token what it
needs.

**Never put a token in a web address or on a command line.** The script sends the token to `curl` as
config on stdin. It never shows in the process list or in a log.

**Keep the GitHub mirror out.** The mirror has no Forgejo token. If the workflow already skips
the mirror with `if: ${{ !startsWith(github.server_url, 'https://github.com') }}`, the report
step skips with it.

## Test it

```bash
./tools/forgejo/notify-on-failure.test.sh
```

CI runs the same test table in the `Failure issue reporter` job.
