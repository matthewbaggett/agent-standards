# Documentation Conventions

How this project's docs are organised, so both humans and agents know where a given fact
should live and where to look for it. Optional to adopt — import it only if the project
actually structures its docs this way; it assumes a `docs/Topics/` directory exists.

This file covers *where* a fact lives. For *how the prose itself should read*, see
[ASD-STE100.md](ASD-STE100.md) — that one applies everywhere, not just to projects using this
structure.

## Root `CLAUDE.md` is an index, not the source

**Before working on any topic, read the relevant file in `docs/Topics/`.** The root
`CLAUDE.md` is a quick-reference and index only — it links to the authoritative doc for each
area rather than duplicating it. When a fact in `CLAUDE.md` and a `docs/Topics/*.md` file
disagree, the Topics file wins; update `CLAUDE.md`'s summary to match.

## `docs/Topics/*.md` — one authoritative file per area

Each file owns one area (e.g. `Testing.md`, `VCS.md`, `Networking.md`, `Auth.md`) and is the
durable place to record something learned about that area. Update the relevant topic file when
you learn something that will matter again; don't let durable facts accumulate only in chat or
in a one-off PR description.

## `docs/Topics/Errata.md` — known quirks and broken things

A short index of things that look wrong but are known, deliberate, or not worth fixing yet
(workarounds, flaky infrastructure, vestigial features). **Read it before debugging anything
that seems weird** — it's often faster than re-discovering a known issue. Entries here
describe **known-broken** things on purpose: when auditing or verifying docs (`/audit-docs`),
check that the *mechanism* being described still exists (the file, flag, or config it blames),
not that the underlying feature works.

## `docs/Plans/` — implementation plans and proposals

Forward-looking documents: a proposed change before it's built, or an in-progress design.
Header convention: `**Status:**` and `**Last updated:**`, then a `Background` section followed
by `Proposal`.

## `docs/Issues/` — deep-dive problem analyses

Investigations into a specific, non-obvious problem — more detail than an `Errata.md` line
warrants. Header convention: `**Scope:**` and `**Last updated:**`. Link the short version from
`Errata.md`; keep the deep dive here so `Errata.md` stays a scannable index.
