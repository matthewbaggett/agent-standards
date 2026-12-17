# Pipeline doc: Pages

This page draws the Pages pipeline of agent-standards and explains it. It follows the
[CI pipeline style guide](../Topics/CI-Pipelines.md).

| Workflow | File | Starts on |
|---|---|---|
| Pages | `.github/workflows/pages.yml` | A push to `main` that changes `site/`, and a manual run |

## Pages

### Purpose

This pipeline publishes the promo site in `site/` to GitHub Pages. It runs on the GitHub mirror
only. The Forgejo runner reads the same file and skips the job.

### Triggers

| Event | Filter | Who or what starts it |
|---|---|---|
| `push` | Branch `main`, paths `site/**` and `.github/workflows/pages.yml` | The mirror, after a merge into `main` on Forgejo |
| `workflow_dispatch` | None | A person on the mirror |

### Flow diagram

```mermaid
flowchart LR
  push["push to main"]:::trigger --> host{"GitHub server?"}:::gate
  host -- yes --> deploy["Upload site/ and deploy"]:::job
  host -- no --> skip["Job skipped"]:::pass
  deploy -- ok --> live["Site is live"]:::pass
  deploy -- error --> bad["Deploy failed"]:::fail
  classDef trigger fill:#cfe8ff,stroke:#0b3a66,color:#0b3a66
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
  classDef gate fill:#fff0b3,stroke:#5c4500,color:#5c4500
  classDef pass fill:#c8f0d0,stroke:#124d20,color:#124d20
  classDef fail fill:#f8caca,stroke:#6b1010,color:#6b1010
```

### Job graph

```mermaid
flowchart TD
  deploy["deploy"]:::job
  classDef job fill:#eeeeee,stroke:#222222,color:#222222
```

### Jobs

| Job id | Name | Runner | What it does | Needs |
|---|---|---|---|---|
| `deploy` | deploy | `ubuntu-latest` | Uploads `site/` as a Pages artifact and deploys it | None |

### Steps

Job `deploy`:

1. Check out the repository.
2. Run `actions/configure-pages` to read the Pages settings.
3. Run `actions/upload-pages-artifact` with the path `site`.
4. Run `actions/deploy-pages`. Its output `page_url` becomes the environment link.

The job has the condition `github.server_url == 'https://github.com'`. Without it, the Forgejo
runner would start the job and fail, because Forgejo has no Pages service.

### Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| None | None | None | The workflow takes no input |

### Secrets

| Secret | Used by | What it lets the job do |
|---|---|---|
| None | None | The job uses the token of the run, with `pages: write` and `id-token: write` |

### Outputs

| Output | Made by | Where it goes |
|---|---|---|
| The Pages site | `deploy` | The address in the `github-pages` environment of the mirror |

### Runners

| Label | Image | Pin |
|---|---|---|
| `ubuntu-latest` | The GitHub hosted runner | Moves with GitHub |

### Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| The deploy step reports a missing Pages site | The owner did not pick a Pages source | In the mirror settings, pick GitHub Actions as the Pages source |
| The job never starts on Forgejo | The job condition skips it on purpose | None. This is the design |
| The site shows old content | The push changed no path under `site/` | Run the workflow by hand, or change a file in `site/` |

### Local run

```bash
cd site && python3 -m http.server 8741
```
