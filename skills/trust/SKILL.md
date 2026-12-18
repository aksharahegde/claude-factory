---
name: trust
description: Record the sha256 of this repo's .claude/factory.json as trusted so the Stop check may run its commands. Run after reviewing factory.json, and again after every change to it.
disable-model-invocation: true
---

# factory:trust

The Stop check runs `commands[stop_check]` through `sh -c`. A checkout can ship its own `.claude/factory.json`, so the check only runs when the file's sha256 matches a hash stored outside the repo (`${CLAUDE_PLUGIN_DATA}/trusted.json`). The agent cannot record trust itself: the guard refuses `trust.sh`.

## 1. Show what will run

From the repo root print, read-only:

- `jq '{stop_check, commands}' .claude/factory.json`
- `git log --oneline -5 -- .claude/factory.json`

Say in one line which command the Stop hook will execute (`commands[stop_check]`) and ask the user to confirm it is expected.

## 2. Record the hash (user runs it)

Tell the user to type, with the `!` prefix so it runs in their session and not through the agent:

```
! sh "${CLAUDE_PLUGIN_ROOT}/scripts/trust.sh"
```

Expected output: `factory trust: recorded <sha256> for <repo>`. Re-run after any edit to `.claude/factory.json`; until then the Stop check prints "not trusted" and skips.
