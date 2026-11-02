# Pipeline docs: {Project name}

<!-- Copy this file to docs/CI-Pipelines.md, or to docs/ci/{workflow-name}.md for one workflow.
Replace each {placeholder}, braces included. Replace the leading … of the style guide link with
the path to agent-standards. Delete each comment. Keep the section order and the colour lines.
The rules are in docs/Topics/CI-Pipelines.md of agent-standards. -->

This page draws each CI pipeline of {Project name} and explains it. It follows the
[CI pipeline style guide](…/agent-standards/docs/Topics/CI-Pipelines.md).

| Workflow | File | Starts on |
|---|---|---|
| {Name} | `.github/workflows/{file}.yml` | {events} |

## {Workflow name}

### Purpose

{One or two sentences. What this pipeline checks or builds, and why.}

### Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `{event}` | {branches, types, or schedule} | {person, bot, or another workflow} |

### Flow diagram

```mermaid
flowchart LR
  push["{event}"]:::trigger --> jobs["{Jobs, as one group}"]:::job
  jobs -- all green --> ok["{Good outcome}"]:::pass
  jobs -- any red --> bad["{Bad outcome}"]:::fail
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
  subgraph {theme}
    job_one["{Job name}"]:::job
    job_two["{Job name}"]:::job
  end
  job_one --> job_two
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef external fill:#e6d9f5,stroke:#3d1f66,color:#3d1f66
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
```

### Jobs

| Job id | Name | Runner | What it does | Needs |
|---|---|---|---|---|
| `{job-id}` | {name} | `{label}` | {one sentence} | {job ids, or None} |

### Steps

{For each job with a step worth explaining: the job id, then a numbered list of its steps.
Say why any odd step exists.}

### Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| `{name}` | {type} | {default} | {one sentence} |

### Secrets

| Secret | Used by | What it lets the job do |
|---|---|---|
| `{NAME}` | `{job-id}` | {one sentence. Never the value} |

### Outputs

| Output | Made by | Where it goes |
|---|---|---|
| {status, artifact, cache, comment, or issue} | `{job-id}` | {where a reader finds it} |

### Runners

| Label | Image | Pin |
|---|---|---|
| `{label}` | `{image}` | {tag or version, and where to move it} |

### Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| {what the reader sees} | {why} | {what to do} |

### Local run

```bash
{exact command}
```
