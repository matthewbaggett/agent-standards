# The screenshot check needs a picture or a stated reason

**Action:** if your project has a pull request that relies on the label `no-visual-change`,
add the line `No visual change: <why>` to its description. The label no longer passes alone.
A project with a user interface can add the gate: see
[UI-Screenshot-Gate.md](../docs/Topics/UI-Screenshot-Gate.md).

The check now reads the UI paths from `.ui-paths`, accepts swatch pages, ignores proof that
the reader cannot see, and fails when git cannot compare the branches. The new shared action
`actions/ui-screenshots` also counts files that `vcs attach` puts on a comment.
