# factory

Private Claude Code plugin that gives any repo deterministic guardrails and a bootstrap command. Plan: `ai-life/docs/specs/software-factory-plan.md`.

## What it does

- `PreToolUse` guard (`scripts/guard.sh`): blocks edits to `protected_paths`, force pushes, pushes to the base branch, `git reset --hard` / `git clean -f` outside a worktree, `rm -rf` on absolute or home paths, `curl | sh`, and commits that stage protected files or secret-looking content. Fails closed on a broken config.
- `Stop` check (`scripts/check.sh`): while `.claude/factory/active` exists, runs `commands[stop_check]` from the project config and blocks the turn on failure.
- `/factory:init`: detects the stack and proposes `.claude/factory.json`, deny rules and ignore lines. Writes only after approval.

Both scripts exit 0 immediately when the repo has no `.claude/factory.json`, so enabling the plugin elsewhere costs nothing. Requires `jq`.

## Install (local)

```
claude plugin marketplace add /Users/aksharadt/Documents/personal/claude-factory
claude plugin install factory@factory-local
```

Enable it per trusted repo: `factory.json` commands run from hooks.

## Test

```
sh scripts/test/guard_test.sh
claude plugin validate --strict .
```
