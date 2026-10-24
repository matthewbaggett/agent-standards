# Pipeline docs: Draw each pipeline

Each project keeps one doc for each CI pipeline. The doc draws the pipeline and explains it in
full. Every project uses the same style and the same template, so a reader finds the same
parts in the same place.

This page holds the style guide and a copy-ready template. See
[CI-Pipelines.md](../CI-Pipelines.md) for this repo's own pipelines, written to this template.
That makes it the worked example.

## What a pipeline is

A pipeline is one workflow file under `.github/workflows/`. Forgejo Actions runs it. A reusable
workflow, which another workflow calls, is a pipeline too. It gets its own section.

## Where the doc goes

| Item | Rule |
|---|---|
| File | One file for the project, or one file for each workflow in a project with many |
| Default path | `docs/CI-Pipelines.md`, or `docs/ci/<workflow-name>.md` with an index |
| Format | Markdown, with the diagrams in Mermaid blocks |
| Why Mermaid | The diagram stays in the repo as text. Forgejo draws it. A diff shows what changed |

A workflow change and its doc change go in the same pull request.

A file that holds more than one workflow repeats each section name. Markdown lint bans two
headings with the same text. So in that file, start each `###` heading with the workflow name
and a colon, as in `### Main gate: Jobs`. A file for one workflow needs no prefix.

## The sections

Each pipeline has these sections, in this order. Don't drop a section. Write `None` when a
section has nothing to say.

| Section | What it holds |
|---|---|
| Purpose | One or two sentences. What the pipeline checks or builds, and why |
| Triggers | Each event, branch filter, and schedule. State who or what starts it |
| Flow diagram | Trigger to outcome. See the diagram rules |
| Job graph | The jobs and their `needs` links. See the diagram rules |
| Jobs | One table row for each job. Name, runner, and what it does |
| Steps | The steps of each job that has a step worth explaining |
| Inputs | Each `workflow_call` input, `workflow_dispatch` input, and `env` value that a caller sets |
| Secrets | Each secret and token by name. Never a value |
| Outputs | Each job output, artifact, cache, status, comment, or issue the pipeline makes |
| Runners | The runner labels and container images. Name the pin |
| Failure modes | Each way the pipeline fails, the cause, and the fix |
| Local run | The command that runs it on your machine |

## Diagram rules

Draw two diagrams for each pipeline. Use Mermaid `flowchart` blocks.

### One flow diagram, trigger to outcome

The flow diagram shows what happens after the event.

- Run it left to right (`flowchart LR`).
- Start with one node for each trigger.
- End with one node for each outcome: a green check, a red check, a comment, or a deploy.
- Show each branch of a decision as a labelled edge.
- Show the jobs as one group, not as separate nodes. The job graph shows them.

### One job graph

The job graph shows what runs, and in what order.

- Run it top to bottom (`flowchart TD`).
- Draw one node for each job. Draw one edge for each `needs` link, from the needed job to the
  job that needs it.
- A job with no `needs` link has no incoming edge. It runs in parallel.
- Put jobs of one theme in one `subgraph`. Name the subgraph for the theme.
- A pipeline with one job draws the steps of that job instead. Draw one node for each step.
- Draw a matrix as one node. Write the matrix axes in its label.

### Node names

| Rule | Example |
|---|---|
| The node id is the job id, with `_` for `-` | `shell_lint` |
| The label is the job's `name:` value, in quotes | `"ShellCheck"` |
| A reusable workflow call shows the called file under the label | `"ASD-STE100 (Vale)<br/>lint-prose.yml"` |
| An edge label is a condition in plain words | `-- mode is full -->` |
| Never put a secret value or a token in a label | |

### Colours

Give each node one of these classes. Add the `classDef` lines to the end of every diagram,
exactly as written. A fixed palette makes every project read the same.

| Class | Meaning | Fill | Text |
|---|---|---|---|
| `trigger` | An event that starts the pipeline | `#cfe8ff` | `#0b3a66` |
| `job` | A job or a step | `#eeeeee` | `#222222` |
| `external` | A reusable workflow, a composite action, or a remote service | `#e6d9f5` | `#3d1f66` |
| `gate` | A job that a branch protection rule requires | `#fff0b3` | `#5c4500` |
| `pass` | A good outcome | `#c8f0d0` | `#124d20` |
| `fail` | A bad outcome | `#f8caca` | `#6b1010` |

```text
classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
classDef job fill:#eeeeee,stroke:#222222,color:#222222
classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

Colour never carries the meaning alone. Every node also has a label that says it.

### Check a diagram

1. Read each Mermaid block. Look for an unquoted bracket or parenthesis in a label.
2. Open the file on Forgejo. Forgejo draws the block, or shows an error.
3. Compare the job graph with the `needs` keys of the workflow file.

## How to write the explanation

The doc explains the pipeline in full. A reader shouldn't need the workflow file to
understand it.

- Write in [ASD-STE100](ASD-STE100.md). Read [Prose-Primer.md](Prose-Primer.md) first.
- Put one fact in each table cell. Use a table for anything you can list.
- Name the file and the line of any trick a reader could overlook.
- Write the reason for a rule that looks odd. A guard step, a retry, and a skip each need one.
- Give the exact local command. Don't write a vague step such as `run the tests`.
- Link a check's own doc instead of copying it.

## Keep it true

| Event | What to do |
|---|---|
| A PR changes a workflow | Change its section and its diagrams in the same PR |
| A PR adds a job | Add a row to Jobs and a node to the job graph |
| A PR removes a job | Remove the row and the node |
| A PR adds a secret | Add it to Secrets by name |
| A runner image changes | Change the pin in Runners |

## Template

Copy the block below into the new doc. Replace each `<placeholder>`. Delete the hint lines.
Keep the section order. Keep the colour lines.

````markdown
# CI pipelines: <Project name>

This page draws each CI pipeline of <Project name> and explains it. It follows the
[CI pipeline style guide](<path to CI-Pipelines.md in agent-standards>).

| Workflow | File | Starts on |
|---|---|---|
| <Name> | `.github/workflows/<file>.yml` | <events> |

## <Workflow name>

### Purpose

<One or two sentences. What this pipeline checks or builds, and why.>

### Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `<event>` | <branches, types, or schedule> | <person, bot, or another workflow> |

### Flow diagram

```mermaid
flowchart LR
  push["<event>"]:::trigger --> jobs["<Jobs, as one group>"]:::job
  jobs -- all green --> ok["<Good outcome>"]:::pass
  jobs -- any red --> bad["<Bad outcome>"]:::fail
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Job graph

```mermaid
flowchart TD
  subgraph <theme>
    job_one["<Job name>"]:::job
    job_two["<Job name>"]:::job
  end
  job_one --> job_two
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
```

### Jobs

| Job id | Name | Runner | What it does | Needs |
|---|---|---|---|---|
| `<job-id>` | <name> | `<label>` | <one sentence> | <job ids, or None> |

### Steps

<For each job with a step worth explaining: the job id, then a numbered list of its steps.
Say why any odd step exists.>

### Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| `<name>` | <type> | <default> | <one sentence> |

### Secrets

| Secret | Used by | What it allows |
|---|---|---|
| `<NAME>` | `<job-id>` | <one sentence. Never the value> |

### Outputs

| Output | Made by | Where it goes |
|---|---|---|
| <status, artifact, cache, comment, or issue> | `<job-id>` | <where a reader finds it> |

### Runners

| Label | Image | Pin |
|---|---|---|
| `<label>` | `<image>` | <tag or version, and where to move it> |

### Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| <what the reader sees> | <why> | <what to do> |

### Local run

```bash
<exact command>
```
````

## Related

- [CI-Pipelines.md](../CI-Pipelines.md) is this repo's worked example.
- `/ci-local` runs a pipeline on your machine with `act`.
- [Workflow-Failure-Issues.md](Workflow-Failure-Issues.md) covers a scheduled workflow that
  opens an issue when it fails.
