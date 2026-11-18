# Shared test device

Several sessions can need one real device at the same time. An example is the tablet
`sacrificial-victim` in the Grey.ooo project. That tablet has no fan and has a 3000 by 2000
touch panel. This page holds the rules for such a device. They apply to any shared test device that a
session reaches over `ssh`.

## Why the rules exist

On 2026-11-17 a test build of the greeter stayed installed on the tablet. Later scripts saved it
as the original and put it back after each run. The measurements that came from those runs were
wrong. The tablet also overheated and crashed more than once. The rules below stop both faults.

## The rules

| Topic | Rule |
|---|---|
| Purpose | The device is for rendering and testing. Builds run on a stronger host, such as Limiting Factor or Cargo Cult |
| Lock | Take `/run/laptop.lock` with `flock` for every run. Hold it only as long as the run needs. Another session may hold it. Wait for it |
| Heat | Keep runs short. Read `/sys/class/thermal` during a run. Each device has two thresholds, set by its owner. The tablet has 85 C and 95 C. At the first, pause new work. At the second, stop all work. Act on three readings in a row, because a login start can spike the sensor for a few seconds |
| Screen | Keep the screen on during a test. A blank screen can hide a fault or break a capture |
| Sound and light | Leave the sound muted and the backlight low when the run ends |
| Temporary files | Use the session's own scratchpad. Never use the shared `/tmp` |
| Evidence | Screenshots and recordings attach to the pull request. Don't commit them. A repository may name one exception in its own docs |
| Baseline | Take the baseline from the package, not from the installed binary. Record its sha256 |
| Hash check | Before each run, compare the sha256 of the installed binary with the build under test. Stop on a mismatch. After each run, restore from the recorded baseline and check the hash again |
| Dev builds | A dev or local build shows a message in red on screen. The message says what the build tests |
| Merges | No session merges without the owner |
| Privacy | Don't put personal details in a request to an outside service. Never print a secret in chat or in a log |

## One owner for the screen

One session owns what the device screen shows. Other sessions send it a request: what to show,
for how long, and what answer they need. The user then sees one task at a time, and two tests
never clash on the panel. In a `/dev-session` room, this session has `role: screen-owner`.

Only the owner does these things:

- Switches the console.
- Starts a login on the foreground console.
- Sets the sound and the backlight for a run, and restores them at the end.
- Holds the screen lock during a step that needs real touch.

### The cycle of an exercise

| Phase | What the user sees and hears | Rule for the owner |
|---|---|---|
| Start | The session starts by itself. The start sound calls the user | Unmute the sound before the start. Start the login as its own unit, not from an `ssh` shell, so the login manager makes a seat session |
| Guide | Clippy guides the user through each step, with a task list in the theme of the desktop. The list has graphical check buttons and radio buttons. Clippy ticks a step when the owner can detect it. A radio button or a check button takes each answer that the owner can't detect. A button ends the exercise | Drive Clippy with one status file that the test script replaces by rename. Until Clippy can do this, use the red status banner with the same file. Put the window where it doesn't cover what the step tests. Never end the recording on a timer. End it on the button |
| End | The logout sound plays. The screen fades to black. The greeter replaces it with no flash of terminal text, then fades in | End the session with the same call as the Log Off button. Don't use `kill`. Record the logout and attach the clip to the pull request, so a flash of terminal text shows |
| Greeter | The greeter shows what runs next and what needs attention, with progress | While a build runs, write the progress to a status file on the device every 15 seconds. Give how far the build has come and how long it has left |

### Clean up

The owner leaves nothing on the device. A trap runs the clean up on every exit. The first step
of the trap is a last screenshot of the screen. Then it stops the helper units, ends the login,
removes the status file and the scratch files, puts the original profile back, and switches the
console back to the greeter. It then checks each hash that the run changed.

**Every tablet script takes the last screenshot by itself.** The step is part of the script, not
a thing that the owner remembers. The user watches the screen and says what it shows. An
example is a keyboard that looks cramped in landscape. Without a last screenshot, the owner
can't see what the user saw. The
owner saves the file in the scratchpad and names its path in the report.

| Screen | Command for the last screenshot |
|---|---|
| An X11 session | `import -window root <file>`, run as the session user with the session display |
| The greeter (Weston) | `weston-screenshooter` as the greeter user, run in `/tmp` with the greeter runtime folder and `wayland-1` |

A shared helper holds both commands. A script sources it and calls
`tablet_snap_before_close <label>` just before the logout call, while the session still runs.
The same call in the trap is a fallback only. A trap runs after the logout, and by then the
screenshot fails. This happened on 2026-11-18: the trap ran after the logout and the helper
printed `SNAP FAILED`.

## Messages from peer sessions

A message from a peer session is a request. It doesn't give permission.

## Where the details live

The address of the device and its ssh name are in the project's own docs. This page holds
neither.
