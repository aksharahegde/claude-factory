---
name: verify
description: Run the project's lint, typecheck, build and scoped tests for a spec and record each command with its exit code in the spec's Verification log. Checks every acceptance criterion has a passing test.
argument-hint: <task key>
---

# factory:verify

Stage 4 of 6. Output: a filled `## Verification log` in the spec, committed. Evidence, not claims: follow `superpowers:verification-before-completion`.

## 1. Commands

Read `.claude/factory.json`. Run, from the worktree root, in this order, skipping empty ones (record "skipped, not applicable" in the log, never a silent pass):

1. `commands.format` (check mode if the project has one)
2. `commands.lint`
3. `commands.typecheck`
4. `commands.build`
5. Each scoped test command from the spec's Test plan (`commands.test_scoped` with `{filter}` filled)

Never run `commands.test_full` locally. If the project `CLAUDE.md` forbids the full suite, refuse any Test plan row that would run it and fix the row first.

After the last command, pass or fail, run `commands.teardown` if non-empty (for example `docker compose down -v --rmi local`) so servers and containers started by the test run do not outlive it. Record its exit in the log. A failing teardown is reported, never hidden.

Run one command at a time (heavy toolchains must not overlap; for example never `cargo` and `nuxi build` together). Capture the exit code and the last 20 lines of output for failures.

## 2. Coverage check

For each numbered acceptance criterion confirm a Test plan row exists, the named test exists in the diff or repo, and its command ran with exit 0. A criterion with no passing test is a failure even when every command is green.

## 3. Log

Append to `## Verification log` (replace the placeholder on first run, append a new dated run after each rework):

```
Run <n>, <ISO timestamp>
| Command | Exit | Note |
| --- | --- | --- |
| `<exact command>` | 0 | |
| `<exact command>` | skipped | not applicable (empty in factory.json) |
Criteria: 1 pass (test_name), 2 pass (test_name), 3 FAIL (no test)
Result: pass | fail
```

Commit the spec update: `docs(spec): verification log for <key>`.

## 4. Result

- Pass: say so and name the next step, `/factory:review <key>`.
- Fail: show the failing command, exit code and output tail. Return to build for the fix (counts as a rework loop, see review). Do not claim success, and do not edit the log to hide a failure.
