# Before and after screenshots: Mark the change

A before and after pair must show the reader what changed in one look. A bare pair makes the
reader hunt for the difference. This page sets one way to mark the change.

This page extends the proof rule in the Version Control System (VCS) page,
[VCS.md](VCS.md#pull-requests). That rule says a visual
pull request carries a before and after pair. This page says how to make the pair readable.

## The rules

| Rule | What it means |
|---|---|
| Same frame | Use the same viewport, scroll position, data, and crop for both shots. Only the change may differ |
| One marker | Draw a magenta outline (`#ff00ff`), 3 px wide, 4 px outside the changed region |
| Mark both shots | Put the outline on the same region in *before* and in *after*. The reader's eye jumps to the same place twice |
| Outline, never fill | Don't tint, blur, or dim the pixels inside. The reader must see the real pixels |
| Outline the container | For an added or removed element, outline its parent. A gap can't hold an outline |
| Number many changes | With two or more regions, put a number badge on each outline. Explain each number in one line under the pair |
| Keep the clean shots | Commit the unmarked shots too. Mark a copy, not the original |
| Pair them side by side | Put before on the left and after on the right, in one table row, with the labels `Before` and `After` |

Don't mark more than five regions. More than five means the change is too big for one pair.
Split it into one pair for each state.

## Take the marked shot with Playwright

Add the outline with a style tag before the shot. An outline takes no layout space, so it moves
nothing. The selector must match the same element in both shots.

```js
const mark = (selector) => page.addStyleTag({
  content: `${selector} { outline: 3px solid #ff00ff !important; outline-offset: 4px !important; }`,
});

await mark('.checkout-summary');
await page.screenshot({ path: 'after-marked.png' });
```

Take the clean shot first, then add the style tag, then take the marked shot. Reload the page
between the before and after pair so the style tag doesn't carry over.

For a full-page shot, also hide the debug toolbar. See the Symfony notes in
[frameworks/symfony/CLAUDE.md](../../frameworks/symfony/CLAUDE.md).

## Mark an existing image

When you can't re-take the shot, draw the outline on the image with ImageMagick. Run it with
`docker run`, not a local install. See [Tooling.md](Tooling.md).

## Lay out the pull request body

Put the pair at the top of the body. Use one table row for each pair. Give each image a short
alt text that names the state.

```markdown
| Before | After |
|---|---|
| ![Cart before, plain total](<commit-pinned address>) | ![Cart after, total with tax line](<commit-pinned address>) |

1. Tax line added under the subtotal.
```

Embed each image by a commit-pinned address. See [VCS.md](VCS.md#pull-requests) for how.

## Check before you hand off

- [ ] Both shots use one viewport, one scroll position, and one data set
- [ ] The outline sits on the same region in both shots
- [ ] Nothing inside the outline has a tint or a cover
- [ ] Each number badge has a one-line note
- [ ] You committed the clean shots beside the marked ones
