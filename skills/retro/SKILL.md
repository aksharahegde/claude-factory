---
name: retro
description: Read the factory run log (runs.jsonl), spot patterns in rework and verify results, and propose at most 3 guardrail changes. Writes nothing without per-change approval.
---

# factory:retro

Optional stage after ship. Input: `${CLAUDE_PLUGIN_DATA}/runs.jsonl` written by `scripts/log-run.sh` (one line per session ended on a factory branch). Argument: `[N]`, how many of the most recent tasks to analyze, default 10.

## 1. Load

1. If `CLAUDE_PLUGIN_DATA` is unset or `runs.jsonl` is missing: say "No run log yet" and stop.
2. Read the whole file. Skip lines that are not valid JSON and report how many were skipped.
3. Runs are tasks, not lines: a task spanning several sessions logs several lines. Group by `repo` and `key` together (the log is shared across repos), keep the last line per pair as that task's outcome, order tasks by that line's `ts`, and keep the last N tasks (N from the argument, default 10; a non-numeric or zero N falls back to 10).
4. Fewer than 5 tasks: print "Not enough data: <n> tasks, need at least 5. Run more tasks first." and stop. Propose nothing.

## 2. Analyze

Fields: `ts, repo, key, tier, spec_status, rework_loops, review_line, verify_result, session_id`.

Report in a few lines: runs per tier, average `rework_loops`, count with `verify_result` of `fail` or empty, count with an empty `review_line` (review skipped). Then open the spec of each task with `rework_loops >= 1` and read its `Rework <n>:` lines in `## Risks / open questions`. Look for a repeated finding, path or mistake across 2 or more tasks. A pattern needs 2 or more occurrences; one-offs are not changes.

## 3. Propose (at most 3)

Each proposal is exactly one of:

| Kind | Target |
| --- | --- |
| `CLAUDE.md` rule | the project's `CLAUDE.md` |
| path entry | `protected_paths` or `high_risk_paths` in `.claude/factory.json` |
| reviewer checklist line | `agents/spec-reviewer.md` |
| guard pattern | `scripts/guard.sh` |

For each: the evidence (task keys and the repeated finding), the kind, the exact text or entry to add, and the file. No evidence from the log, no proposal. Fewer than 3 is fine; zero is fine ("no repeated pattern").

## 4. Apply

Ask per proposal, one at a time: apply, edit, or skip. Write nothing before an explicit yes for that proposal. Never batch-approve. `.claude/factory.json` is a protected path: show the entry and tell the user to add it themselves. Reviewer checklist and guard edits land in the plugin files; when retro runs in another repo these sit in the plugin cache and a plugin update overwrites them, so make those two edits in the claude-factory source repo instead. After applying, commit each change separately with a Conventional Commit message.
