# Swatches: Portable pages that show a design

A swatch is a page that shows a style or design choice. It shows a color palette, a type
scale, a spacing set, a component, or a layout. A reader judges a design faster from a swatch
than from a description. This page sets how to make one, and when to commit one.

## The rules

| Rule | What it means |
|---|---|
| Browser presentation | Show each swatch in a browser. Don't describe it in chat only |
| Portable HTML | Make each swatch one HTML file. Put the CSS and the script inside it. Load no outside font, script, image, or style sheet. The file must open from disk with no server |
| Fit for the repo | The file is documentation. Keep it small, readable, and free of secrets and personal data |
| Discuss before you commit | Hold a few rounds of talk with the user about the design choices first |
| No commit before agreement | Don't commit a swatch until the user agrees to its design |
| No PR before agreement | Don't open a pull request for a swatch until the user agrees to its design |

## The workflow

1. Build the first swatches as local files. Open them in the browser pane. Don't commit them.
2. Ask the user for design decisions with [button questions](../../CLAUDE.md#asking-a-decision-offer-buttons-with-a-recap). Give each option a name and a recommendation.
3. Change the swatches after each answer. Show the new version.
4. Repeat steps 2 and 3. Plan at least two rounds. Stop when the user agrees.
5. Commit the agreed swatches. Put them in the repo's documentation folder, for example `docs/swatches/`.
6. Open the pull request. Show a screenshot of each swatch in the body. See
   the Version Control System (VCS) page, [VCS.md](VCS.md#pull-requests).

## What a swatch page holds

| Part | Content |
|---|---|
| Title | The name of the design, and the date |
| Token table | The name, the value, and the use of each token |
| Rendered example | The real colors, type, or component, drawn from the same tokens |
| Light and dark | Both themes, when the design has both |
| Contrast | The contrast ratio of each text and background pair |

A swatch takes its values from the design tokens. Don't type a value twice. A change to a
token must change the example.

## Why

A reader needs a swatch only for the decision it shows. A committed swatch that the user never
saw becomes a design by accident. The rounds of talk come first, so the repo keeps only a
design that a person chose.
