# Changelog files

Each change that asks a consuming project to act adds one file here. Two branches then never
edit the same lines. A file stays. No release step joins or removes it.

Name the file `YYYY-MM-DD-short-name.md`, in lower case. Line 1 is the title. The text opens
with the action:

```markdown
# The janitor clears waiting sessions

**Action:** read your `grants.sweep` words again.
```

Use `**No action.**` when a project does nothing. `scripts/check-changelog.sh` checks the name
and the shape. The older entries are in [CHANGELOG.md](../CHANGELOG.md).

## Read the new entries after a bump

List the files that arrived between your old pin and the new one:

```bash
git -C .claude/agent-standards diff --name-only --diff-filter=A <old>..HEAD -- .changelog/
```

Read each file. Then run `.claude/agent-standards/bin/install.sh`.
