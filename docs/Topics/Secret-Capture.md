# Secret capture: Get a secret from the user without leaking it

How an agent gets a key, a password, or a cookie from the user. Use this method every time. Never ask the user to paste a secret into chat. A pasted secret lives in the transcript for good.

## The method

The user types the secret into a file. The agent never sees the value.

1. Pick the file's place. See [The rule](#the-rule) first.
2. Write a placeholder file. Name each field, and leave each value empty.
3. Make sure the repo's `.gitignore` covers the file. Check with `git check-ignore <path>`.
4. Open the file in the file pane.
5. Ask the user to type each secret into the file and save it.
6. After the save, check that each value is non-empty. Print no value.

The check prints nothing when it passes. For example:

```bash
test -n "$(sed -n 's/^API_KEY=//p' <path>)" || echo "API_KEY is empty"
```

Never run `cat` on the file. Never print a value, even in part.

## The flaw

A save can put the secret into the transcript. After the user saves, the desktop app adds a "file changed on disk" note to the session. The note holds the whole file. The typed secret goes into the transcript with it.

This happened in a Grey.ooo/Infrastructure session on 2026-10-11. The agent had written the file, named the password field, and opened it in the file pane. A secret was certain to go in, and the note then carried it.

## The echo test

The test ran on 2026-10-13 in a real desktop session. It used a fake secret. It tried two kinds of file.

| File | Result |
|---|---|
| The session wrote the file and opened it in the file pane. Then the file changed on disk | The note appeared. It showed the whole file, with the fake secret. The secret leaked into the transcript |
| The session never wrote, read, or opened the file. The file sat in a folder the session never touched | No note appeared. The secret stayed out of the transcript |

### What the test settled

- A file that the session wrote and opened leaks its content into the transcript when it changes.
- A file that the session never wrote, read, or opened stays out of the transcript when it changes.

### What the test left open

The first test changed the file with a script. It used no typed save in the file pane. Nobody has tested a typed save in the pane. A typed save can behave in another way.

The test also left out a file that the session reads after the save. Treat a read as unsafe.

## The rule

Pick the file's place before you invite the user to type. The echo can't happen if the session never touches the file.

- Use a path that the session has never read, written, or opened.
- Use a folder that the session has never touched.
- Don't read, write, or open the file before the user saves.
- Don't open the file in the file pane when the session wrote it first.
- After the user saves, check only that each value is non-empty. Use a test that prints nothing.
- Never run `cat` on the file.

Step 2 of the method has the agent write the placeholder. That conflicts with this rule. The echo test covered only a file that the session never wrote. Prefer to ask the user to create the file at a path you name. Then the session has never written it. Nobody has tested a placeholder that the agent writes in a folder it never touched. Treat that as unsafe until a test proves it.

## Related

- [Auto-Mode.md](Auto-Mode.md): put no secret in a shared block.
- [Claude-in-CI.md](Claude-in-CI.md): a credential that a pipeline holds.
