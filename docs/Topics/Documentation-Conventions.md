# Documentation conventions

This page describes how this project organizes its docs. Use it to find where a fact belongs.
Optional to adopt: import it only if the project uses a `docs/Topics/` directory this way. It
assumes that directory exists.

This file covers *where* a fact lives. See [Prose-Primer.md](Prose-Primer.md) for *how the prose
itself should read*, and [ASD-STE100.md](ASD-STE100.md) for the full standard behind it. Both
apply everywhere, not just to projects that use this structure.

## Root `CLAUDE.md` is an index, not the source

**Before you work on any topic, read the relevant file in `docs/Topics/`.** The root
`CLAUDE.md` is a quick-reference and index only. It links to the main doc for each area,
instead of copying it. When a fact in `CLAUDE.md` and a `docs/Topics/*.md` file disagree, the
Topics file wins. Update `CLAUDE.md`'s summary to match.

## `docs/Topics/*.md`: One main file per area

Each file owns one area, for example `Testing.md`, `VCS.md`, `Networking.md`, or `Auth.md`.
Each file is the lasting place to record what you learn about that area. Update the right
topic file when you learn something that will matter again. Don't let lasting facts pile up
only in chat, or in a one-off PR note.

## `docs/Topics/Errata.md`: Known quirks and broken things

This file is a short list of things that look wrong. Some issues are still open. Some are
choices made on purpose. Some just aren't worth fixing yet (a workaround, a flaky test setup, an
old, unused feature). **Read it before you debug anything that looks strange.** Reading it
first is often faster than finding the same bug twice.

Entries here describe **known-broken** things on purpose. When you check docs (`/audit-docs`),
check that the *thing* an entry names still exists: the file, flag, or setting it blames. Don't
check that the underlying feature works.

## `docs/Plans/`: Implementation plans and proposals

Forward-looking documents: a proposed change before it's built, or an in-progress design.
Header convention: `**Status:**` and `**Last updated:**`, then a `Background` section followed
by `Proposal`.

## `docs/Issues/`: Deep-dive problem analyses

A deep look at one problem that isn't obvious. This file holds more detail than an `Errata.md`
line needs. Header convention: `**Scope:**` and `**Last updated:**`. Link the short version
from `Errata.md`. Keep the deep dive here, so `Errata.md` stays a quick list.
