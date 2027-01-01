# A clearinghouse never stops to ask

**Action:** run `.claude/agent-standards/bin/install.sh` and commit the result. It links and
registers `hooks/clearinghouse-no-ask.sh`.

A clearinghouse now puts each question in the queue. The questions keeper or the metatron asks
it. The clearinghouse goes on with its work. It does not act as the metatron when none runs.

The new hook stops the tools that ask. It acts only on a session whose title ends
`: clearinghouse`.

Check your own `CLAUDE.md` and `briefs.md`. A rule there may still tell the clearinghouse to ask
the user. Change it to use the queue.
