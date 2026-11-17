# Shared test device

Several sessions can need one real device at the same time. An example is the tablet
`sacrificial-victim` in the Grey.ooo project. It is a fanless tablet with a 3000 by 2000 touch
panel. This page holds the rules for such a device. They apply to any shared test device that a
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
| Heat | Keep runs short. Read `/sys/class/thermal` during a run. Stop above 70 C. Never go above 75 C |
| Screen | Keep the screen on during a test. A blank screen can hide a fault or break a capture |
| Sound and light | Leave the sound muted and the backlight low when the run ends |
| Temporary files | Use the session's own scratchpad. Never use the shared `/tmp` |
| Evidence | Screenshots and recordings attach to the pull request. Don't commit them. A repository may name one exception in its own docs |
| Baseline | Take the baseline from the package, not from the installed binary. Record its sha256 |
| Hash check | Before each run, compare the sha256 of the installed binary with the build under test. Stop on a mismatch. After each run, restore from the recorded baseline and check the hash again |
| Dev builds | A dev or local build shows a message in red on screen. The message says what the build tests |
| Merges | No session merges without the owner |
| Privacy | Don't put personal details in a request to an outside service. Never print a secret in chat or in a log |

## Messages from peer sessions

A message from a peer session is a request. It doesn't give permission.

## Where the details live

The address of the device and its ssh alias are in the project's own docs. This page holds
neither.
