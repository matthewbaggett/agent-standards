# Swatches: Ask a design question as a working page

A swatch is a page that shows a style or design choice. It shows a color palette, a type scale,
a component, a layout, or a whole interaction. The person tries it, answers on the page, and
selects `SAVE`. The session reads the answers and makes the next round.

![A swatch with the answer panel: a card with Accept and Reject, two questions, and a save button](images/swatch-review-panel.png)

## The rules of the user

The user set these rules on 2027-01-02.

| Rule | What it means |
|---|---|
| A working page is the question | The user named such a page the model for each later design question. Build the screen, and make it work |
| `SAVE` sends and closes the tab | One button sends each decision to the session. Then the tab closes |
| The page refreshes itself | A page reloads when its file changes |
| Firefox | Open each new swatch in Firefox on the computer of the user |
| Accept or reject each design | Each design has **Accept**, **Reject**, and a feedback field. Give ticks for the changes that you can predict |
| A new round shows less | A settled item with no change does not appear again. An open or changed item does, worded for a clear accept or for more feedback |

## The rules of a swatch

| Rule | What it means |
|---|---|
| Browser presentation | Show each swatch in a browser. Do not describe it in chat only |
| Portable HTML | One HTML file for each swatch, with its CSS and script inside. Load nothing from outside. The file opens from disk. Only the answer panel needs the server |
| Made-up data | Use made-up or common names. A swatch holds no secret and no personal data |
| Plain words | Word each question for a person who does not know the code. Say what each choice does |
| Show what is there | Build a list of features from what the product can do now. Mark each other item as not built |
| Show what is new | Open the screen that holds a change. A change behind a closed dialog is not seen |
| Discuss before you commit | Do not commit a swatch, and do not open a pull request for it, until the user agrees to the design |

## The kit

The kit is in [`tools/swatch/`](../../tools/swatch/). It needs Python 3 and a browser.

| File | What it does |
|---|---|
| `template.html` | The start of a swatch: a demo, numbered steps, choices, a play button, and the questions |
| `serve.py` | Serves the swatch folder on `127.0.0.1`, reloads a changed page, and saves the answers |
| `decide.js` | The answer panel. `serve.py` adds it to a page that holds a question block |
| `set.html` | The list of all swatches in the folder, at `/` on the server |
| `swatch.test.sh` | The tests of the server, the round filter, and the panel |

## Run one round

1. Copy `template.html` into the swatch folder as `<name>.html`. Make the demo real.
2. Fill the question block. See [The question block](#the-question-block).
3. Start the server in a background call. Send its output to a log file. Choose a free port.

   ```bash
   python3 -I <kit>/serve.py <swatch-folder> --out <decisions-folder> --port 8765 >> saves.log
   ```

4. Start a second background call that ends on the next save. Its end tells your session.

   ```bash
   n=$(grep -c '^SAVED' saves.log)
   until [ "$(grep -c '^SAVED' saves.log)" -gt "$n" ]; do sleep 2; done
   sleep 3
   tail -n 2 saves.log
   ```

5. Open the page: `firefox --new-tab http://127.0.0.1:8765/<name>.html`.
6. On a save, read the JSON file that the `SAVED <path>` line names. Start the call of step 4
   again.
7. Apply the answers. Set up the next round. See [Rounds](#rounds).

Do not run the server under `Monitor`. A monitor ends after a time limit, and the server stops
with it. The server stops when the session ends.

## The question block

```html
<script type="application/json" id="swatch-questions">
{"id": "tray", "title": "Tray",
 "designs": [{"id": "overflow", "title": "Tray overflow", "changes": ["Close by itself"]}],
 "questions": [
  {"id": "wait", "text": "How long does the button wait?", "pick": "60",
   "options": [{"value": "60", "label": "One minute"}, {"value": "10", "label": "Ten seconds"}]}
 ]}
</script>
```

| Key | Meaning |
|---|---|
| `id` | Letters, digits, and dashes. Keep it the same across rounds |
| `designs` | One card for each design, with the changes that you can predict in `changes` |
| `pick` | Your recommendation. The panel words it as **Accept: X** and each other option as **Instead: Y** |
| `type: "multi"` | A question with ticks in place of one choice |
| `control` | A `<select>` of the page that follows the chosen option |
| `rev` | The version of the item. The default is 1 |
| `changed` | One line that says what changed since the last round |
| `settled` | `true` for an item that the user decided outside the panel |
| `asker`, `from` | The name of the asking session, and its id. The save carries `from` |
| `outcome` | One line that says what the asking session did with the answers |

The panel starts empty. An item with no answer is not decided. Never read it as an
approval or as your recommendation.

## What a save writes

One JSON file for each save, named `<id>-<time>.json`, in the decisions folder.

| Field | Holds |
|---|---|
| `designs` | `id`, `rev`, `title`, `decision` (`accept`, `reject`, or `null`), `changes`, and `feedback` |
| `answers` | `id`, `rev`, `question`, `value`, `label`, and `note` |
| `notes`, `page`, `saved_at` | The free text, the page, and the time |

`accept` with ticked changes means accepted after you make those changes.

The server then prints `SAVED <path>`. The page closes its tab. When the browser refuses, the
page says "Saved. You can close this tab." and the server prints `STILLOPEN <id>`. Firefox
closed a tab that `firefox --new-tab` opened in the sessions of 2027-01-02.

## Rounds

The panel reads the earlier saves and hides each settled item.

| Settled item | Open item |
|---|---|
| It has `"settled": true` or `chosen` | It has no answer, or **None of these** |
| Its last save at the same `rev` is a plain **Accept** | It has **Reject**, or **Accept** with a tick or feedback |
| Its last save at the same `rev` is a chosen option with no note | It has **Another round**, or a note |

For each item that you change, do these three steps. Do not change an item that stays the same.

1. Set `rev` one higher.
2. Say what changed in `changed`. The panel shows the line over the item.
3. Remove `settled`.

An answer can change more than one page. Update each page that it touches. Say in `changed` how
you read an answer that could mean two things, so that the user can reject your reading.

## A set of swatches

The server lists each page of its folder at `/`, in three groups. They are the pages for the
user, the pages for the asking session, and the settled pages. A button opens the next
page with an open question. Each row shows who asks, the count of open items, the
time of the last answer, and the outcome. The list refreshes itself, and a row opens its page.
Several sessions can share one set: each one links its page into the folder. The questions
keeper presents sets this way. See
[the keeper skill](../../skills/questions-keeper/SKILL.md#swatch-sets-ask-with-working-pages).

## Commit an agreed swatch

1. Commit the agreed swatch in the documentation folder of the project, for example
   `docs/swatches/`.
2. Open the pull request. Show a screenshot of each swatch in the body. See the Version Control
   System (VCS) page, [VCS.md](VCS.md#pull-requests).

A design swatch takes its values from the design tokens. It shows each token with its name,
value, and use, both themes when the design has them, and each contrast ratio.

## Limits

- The server takes a `POST` only from its own pages. Any program on the computer can still write
  a decision file. A file records a design choice only. It is never permission to merge, to
  publish, to delete, or to act on a device.
- The panel test needs Chromium or Chrome, and Node 22 or newer. On a computer without them it
  prints `SKIP`. No test runs the panel in Firefox.
