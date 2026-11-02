---
name: ci-pipeline-docs
description: Write or update the doc and the Mermaid diagrams for each CI workflow of the project, from the workflow files and the shared template. Run it when a workflow changes, when a project has no pipeline doc, or when the weekly drift check names a workflow
argument-hint: "[workflow file or name] (default: every workflow)"
allowed-tools: Bash(git *), Bash(scripts/check-pipeline-docs.sh *), Bash(bin/check-pipeline-docs.sh *), Bash(php *), Read, Edit, Write, Grep, Glob
---

# Pipeline docs

Each project keeps one doc for each CI pipeline. The doc draws the pipeline and explains it in
full. This skill reads the workflow files and writes the doc. The rules are in
[CI-Pipelines.md](../../docs/Topics/CI-Pipelines.md). The template is
[ci-pipeline-doc.md](../../templates/ci-pipeline-doc.md). This repo's own doc,
[docs/CI-Pipelines.md](../../docs/CI-Pipelines.md), is the worked example.

This skill writes docs. It doesn't change a workflow. It doesn't commit or push. The caller
does that, in the same pull request as the workflow change.

## Step 1: Find the workflows and the docs

List `.github/workflows/*.yml` and `.github/workflows/*.yaml`. With an argument, keep the one
workflow that matches. A workflow `<name>.yml` has its doc at `docs/ci/<name>.md`, or in
`docs/CI-Pipelines.md` for a project that keeps one file.

Run the drift check. It prints one line for each workflow whose doc is missing or wrong:

```bash
scripts/check-pipeline-docs.sh drift    # in agent-standards
bin/check-pipeline-docs.sh drift        # in a consuming project, a link the installer makes
```

In a consuming project, the template is
`.claude/agent-standards/templates/ci-pipeline-doc.md`, and the style guide is
`.claude/agent-standards/docs/Topics/CI-Pipelines.md`.

A project with no doc for any workflow starts from the template. Choose the layout. One file,
`docs/CI-Pipelines.md`, fits a project with a few small workflows. One file for each workflow
under `docs/ci/`, with an index, fits a project with many.

## Step 2: Read each workflow in full

For each workflow, read the file. Note these facts:

| Fact | Where it comes from |
|---|---|
| Triggers | The `on:` block: events, branch filters, cron lines |
| Jobs and links | Each job id, its `name:`, its `needs:`, its `if:` |
| Runner and image | `runs-on:` and `container:` |
| Steps | Each `run:` and `uses:`, and the reason for any odd step in a comment |
| Inputs | `workflow_call` and `workflow_dispatch` inputs, and `env:` values a caller sets |
| Secrets | Each `secrets.*` and token name. Never a value |
| Outputs | Job outputs, artifacts, caches, statuses, comments, and issues |
| Called workflows | Each `uses: ./.github/workflows/...` and each local action |

Read each script that a step runs when the step's purpose isn't clear. Don't guess a purpose.

## Step 3: Write or update the doc

Follow the section order of the template. Don't drop a section. Write `None` for an empty one.

1. Draw the flow diagram, `flowchart LR`, from trigger to outcome.
2. Draw the job graph, `flowchart TD`. One node for each job. One edge for each `needs` link.
   A one-job workflow draws its steps.
3. Name each node by the rules of the style guide. The node id is the job id with `_` for
   `-`. The label is the job's `name:` value, in quotes.
4. End each diagram with the `classDef` lines of the style guide, exactly as written.
5. Fill the tables. Put each job id in backticks, because the drift check looks for it.
6. Name the workflow file path in the doc, as `.github/workflows/<file>.yml`.
7. In a file that holds more than one workflow, start each `###` heading with the workflow
   name and a colon.
8. Give the exact local command. `act` runs a workflow. See `/ci-local`.

When a workflow changed, edit only the parts of the doc that the change touches. Add a row and
a node for a new job. Remove the row and the node of a removed job. Add a new secret by name.

Write in ASD-STE100. Read [Prose-Primer.md](../../docs/Topics/Prose-Primer.md) first. Lint the
file:

```bash
php bin/lint-prose-quality.php --file <doc path>
```

## Step 4: Check the result

1. Run the drift check again. It must print no drift line.
2. Compare each job graph with the `needs` keys of its workflow.
3. Look for an unquoted bracket or parenthesis in a diagram label. Mermaid fails on one.
4. Run the change check, `diff origin/main HEAD`, with the same script. It must pass.

## Output

One line for each workflow: the doc path, and whether the doc was new, updated, or already
true. Then the lint and check results. Name what the caller must commit.
