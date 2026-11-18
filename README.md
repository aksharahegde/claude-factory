# factory

Private Claude Code plugin that gives any repo deterministic guardrails and a bootstrap command. Plan: `ai-life/docs/specs/software-factory-plan.md`.

## What it does

- `PreToolUse` guard (`scripts/guard.sh`): blocks edits to `protected_paths`, force pushes, pushes and `git merge` on the base branch, `gh pr merge` unless `auto_merge` is on and the PR targets `develop_branch`, `git reset --hard` / `git clean -f` outside a worktree, `rm -rf` on absolute or home paths, `curl | sh`, and commits that stage protected files or secret-looking content. Fails closed on a broken config.
- `Stop` check (`scripts/check.sh`): while `.claude/factory/active` exists, runs `commands[stop_check]` from the project config and blocks the turn on failure.
- `/factory:init`: detects the stack and proposes `.claude/factory.json`, deny rules and ignore lines. Writes only after approval.

- Pipeline skills, one per stage, handoff via the spec file: `/factory:intake` (AiVyuha key, GitHub issue or text), `spec` (Gate 1), `build` (worktree + TDD), `verify` (commands + exit codes into the spec), `review` (`spec-reviewer` agent + `/code-review`, max 2 rework loops), `ship` (PR into `develop_branch` with spec link, AC checklist, verification log, then self-review and merge when checks and review are green; tier `high` or a base-branch PR is left for a human).

## Branch model

- `base_branch` (for example `main`): protected. No direct push, no local merge, no agent merge. Humans merge `develop` into it via PR.
- `develop_branch` (for example `develop`): agents work freely. Worktrees and task branches are cut from it unless the user names another source branch. PRs target it and are merged by the agent.
- `auto_merge`: `true` enables autonomous merge into `develop_branch`. Set `false` (or `develop_branch` to `""`) to restore human-only merging.

- Run log (`scripts/log-run.sh`, `SessionEnd`): on a session ending on `<branch_prefix><key>` with a spec file, appends one JSON line to `${CLAUDE_PLUGIN_DATA}/runs.jsonl`: `ts, repo, key, tier, spec_status, rework_loops` (count of `Rework <n>:` lines under `## Risks / open questions`), `review_line, verify_result` (last `Result:` in the Verification log, normalised to `pass`, `fail` or empty), `session_id`. One line per session id; always exits 0, errors go to stderr. Needs `jq` and `CLAUDE_PLUGIN_DATA`.
- `/factory:retro [N]`: groups the log by task key (last line per task), analyzes the last N tasks (default 10), needs at least 5 tasks, proposes at most 3 changes (`CLAUDE.md` rule, `protected_paths`/`high_risk_paths` entry, reviewer checklist line, guard pattern) and writes each only after you approve it.

Both guard scripts exit 0 immediately when the repo has no `.claude/factory.json`, so enabling the plugin elsewhere costs nothing. Requires `jq`.

## Install (local)

```
claude plugin marketplace add /Users/aksharadt/Documents/personal/claude-factory
claude plugin install factory@factory-local
```

Enable it per trusted repo: `factory.json` commands run from hooks.

## Test

```
sh scripts/test/guard_test.sh
sh scripts/test/log_run_test.sh
claude plugin validate --strict .
```
