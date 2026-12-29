# A stop asks the session to settle its guesses

**Action:** run `.claude/agent-standards/bin/install.sh`, then commit `.claude/`. A new Stop
hook reads the recent transcript. It holds a turn once when a guess or an unchecked fact is
still open. See [Open-Guesses.md](../docs/Topics/Open-Guesses.md).
