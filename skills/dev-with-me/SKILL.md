---
name: dev-with-me
description: Start a coworking session with the user. Bring up a testable environment for this worktree, open it in the built-in browser pane, and then make changes with the user in small steps while they watch. Hold all commits until the user ends the work, then split it into commits and pull requests. In a /dev-session clearinghouse, start the coworking in a new subsession. In any other session, run it here. Use when the user types /dev-with-me, or asks to `work with me`, `cowork`, or `pair` on a feature with a live preview.
argument-hint: "<topic>  the topic of the work, for example: the settings page"
---

You and the user work on one topic together. The user watches the app in the browser pane
and tells you what to change. You change it, reload, and show the result. The session is
interactive: keep each step small and show each change at once.

## Step 0: Where to run

1. Find out if this session is a `/dev-session` clearinghouse. It counts as one when its title ends
   in `clearinghouse`, or when it started the sessions of `.claude/dev-session.yaml`
   (`list_sessions` with `linked: true` shows sessions that it started).
2. **In a clearinghouse:** don't cowork here. A clearinghouse coordinates and doesn't write
   code. Start a subsession with `start_session`: `initiation` `user_asked`, `context`
   `fresh`, its own worktree, title `Cowork: <topic>`, and the brief
   `Run /dev-with-me <topic> in this project.` Put the user's words about the topic in
   `background`. Record the session in the room like any other session. Tell the user, with a
   link to the session, that the coworking runs there. Then stop.
3. **In any other session:** continue with Step 1 here.

## Step 1: Read the project

1. Read the project's topic file for the area of work (for example `docs/Topics/Settings.md`),
   and the files about how to run the app (`CLAUDE.md`, `docs/Topics/Worktrees.md`).
2. Read the git status. Uncommitted changes from before belong to the user. Never revert
   them and never put them in your commits unless the user says so.
3. Never commit. The user asks for commits at the end. Say this once, in one line.

## Step 2: Bring up the environment

Use the lightest environment that shows the topic. Prefer a host-native server to a full
container stack: it starts in seconds and it uses no docker networks.

1. Find the port of the worktree. A worktree hook writes it to
   `.claude/settings.local.json` (`env.APP_PORT`). If there is no port, use a free one.
2. Make sure the dependencies and the local database are ready. Run the migrations. Never
   reset a database that has data in it.
3. Add a configuration to `.claude/launch.json` for the host-native server on that port, if
   it lacks one. Keep the configurations that are there. The file is local and stays
   out of git.
4. Start the server with `preview_start` and the configuration name. Never start a dev server
   with Bash.
5. Start each watcher that the topic needs (for example a CSS build in watch mode) as a
   background Bash command. A watcher has no port, so `preview_start` can't hold it.
6. Use the full container stack only when the topic needs a service that the host-native
   mode lacks (a queue, object storage, real-time updates, mail).

The project lists its server command, its watchers, its database, and its sign-in in its own
topic file. Read that file in Step 1. If the project has no such file, ask the user for the
four items once, and offer to write them to a topic file at the end.

## Step 2b: Start the test chaser

The coworking session runs no test suites. A suite takes minutes, and the user waits on
each step. A second session, the test chaser, runs the tests in the background and reports
failures back.

1. **In a `/dev-session` room:** send the brief below to the clearinghouse. It starts the
   subsession. Never start it yourself.
2. **With no room:** start the subsession with `start_session`: `initiation` `user_asked`,
   `context` `fresh`, `use_worktree` false, title `Test chaser: <topic>`.
3. The brief gives: this worktree's folder, the project's test commands, and these rules.
   Edit no file, commit nothing, switch no branch. Run the suites when the coworking session
   says that new work is ready. Report each failure to the coworking session with
   `SendMessage`: the test, the assertion, the file, and the line. Report all green once.
   Stop when the coworking session says that the work is in the PR.
4. In the coworking session, write the tests with the change, but never run them. Fast checks
   are still fine: a syntax check, a template lint, PHPStan on one file. Fix each failure that
   the chaser reports.

## Step 3: Show it

1. Open the page of the topic in the browser pane. Put the app in the state of the topic (for
   example, select an option in the settings and save it).
2. Take a screenshot to make sure the page shows correctly, and to start the frame.
3. Tell the user in two or three lines: the address, the sign-in, the content of the screen, and that
   you wait for their direction.

## Step 4: The loop

For each request from the user:

1. Make the change.
2. Reload the page, or wait for the watcher. Take a screenshot to show the result.
3. Read the console for errors when the change has script or markup.
4. Report in one or two lines. Ask only when the user must choose.

Keep a running list of the changes in the task list, grouped by the commit or pull request
that each one will go into. This makes the split at the end easy.

When the user goes to a new page or a new state, follow them there in the pane.

## Step 5: The end

When the user ends the work:

1. Show the groups of changes. Propose the commits and the pull requests. Get the user's
   approval of the split.
2. For each group, run the project's quality gate and capture the visual evidence that the
   project needs (for example, the screenshots that the project's pull request rules need).
3. Commit, push, and open each pull request only after the user approves it.
4. Stop the server with `preview_stop` and stop each background watcher.
