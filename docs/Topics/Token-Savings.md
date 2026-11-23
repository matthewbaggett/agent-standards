# Token savings

Measured on 2026-11-23 over 140 transcript files of 8 days (about 15,000 turns, one model).
Cost unit: cache read x0.1, cache write x1.25, input x1, output x5. Total: 408 million units.
Each turn reads its whole context again, so cost follows context size.

| # | Finding | Evidence | Saving | Fix | Issue |
|---|---|---|---|---|---|
| 1 | Sessions above 400,000 tokens | 12 of 140 files carry 60 percent of the spend | up to 30 percent | Hand over at 250,000 tokens (project brief rule) | [rustlancer#1191](https://git.grey.ooo/freelancer/rustlancer/issues/1191) |
| 2 | `@`-import of `VCS.md` (about 28,000 tokens) | 21 percent of a fresh window | about 10 percent | Import [VCS-Digest.md](VCS-Digest.md) and read `VCS.md` at the point of action | [#551](https://git.grey.ooo/Grey.ooo/agent-standards/issues/551) |
| 3 | Stop hooks force extra turns | 599 hook messages, 13.7 percent of spend. 70 of 221 coordinator hook turns made no tool call and wrote no text | about 10 percent | `AGENT_STANDARDS_COORDINATOR=1` lets a coordinator stop | [#552](https://git.grey.ooo/Grey.ooo/agent-standards/issues/552) |
| 4 | A coordinator wakes for each worker event | idle notices and messages are 42 percent of its spend | about 7 percent | Workers report idle, blocked or done only | [rustlancer#1192](https://git.grey.ooo/freelancer/rustlancer/issues/1192) |
| 5 | A skill body of 67 KB | loaded 11 times by one coordinator | 2 to 3 percent | Split it into a core and topic files | [rustlancer#1190](https://git.grey.ooo/freelancer/rustlancer/issues/1190) |

## Rules for a consuming project

- Import `CLAUDE.md` and the digest. Don't import `VCS.md` or `Tooling.md`.
- A coordinator session sets `AGENT_STANDARDS_COORDINATOR=1` in its environment. The hooks
  `check-named-work.sh`, `check-green-claims.sh` and `check-draft-pr.sh` then let it stop.
- Read a long output with a tail or a limit.

## Not done

The 30-minute block budget of [#552](https://git.grey.ooo/Grey.ooo/agent-standards/issues/552)
(a state file for each session) is not built. The opt-out covers the main cost.
