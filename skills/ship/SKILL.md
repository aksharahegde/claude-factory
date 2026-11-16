---
name: ship
description: Push the task branch, open the PR with spec link, acceptance checklist and verification log, and write back to the task source. Never merges. Run only when typed.
disable-model-invocation: true
argument-hint: <task key> [base]
---

# factory:ship

Stage 6 of 6. Output: a PR and a task comment. Gate 2 (merge) is the human's.

## 1. Preconditions (stop if any fails)

- Spec exists with the review line from `factory:review` and a verification run with `Result: pass`.
- `git status` clean on `<branch_prefix><key>`. The current branch is not the base.
- Base: argument 2, else `Base:` in the spec, else `base_branch`.

## 2. Push and PR

Follow the `git-pr` skill steps (stage by name, push with `-u`, `gh pr create --base <base>`), but with this body instead of its template. Build it from the spec file, do not paraphrase:

```
## Summary
- <one bullet per logical change, why first>

Spec: <spec_dir>/<key>-spec.md (<permalink on the branch>)
Task: <url or key>   (github source: add `Closes #N`)
Risk tier: <tier>    Rework loops: <n>

## Acceptance criteria
- [x] 1. <criterion text> (test: <name>)
- [x] 2. <criterion text> (test: <name>)

## Verification log
| Command | Exit |
| --- | --- |
| `<command>` | 0 |

## Notes
<open questions from the spec, or none>
```

A criterion that is not satisfied is `- [ ]` with a reason; do not tick it to make the PR look complete. Title: Conventional Commit style, key in parentheses, for example `feat(chat): add X (AIV-123)`.

Never push to the base branch, never force-push, never run `gh pr merge`.

## 3. Write back

| Source | Action |
| --- | --- |
| aivyuha | `tasks_comment` with the PR URL. Leave the status in progress until merge. |
| github | `gh issue comment N` with the PR URL |
| text | none |

## 4. Cleanup marker

Remove the Stop-hook marker in the worktree: `rm -f .claude/factory/active`.

## 5. After the human merges

When the user says the PR is merged: run `close-pr` only if they ask for local cleanup. For aivyuha call `tasks_complete` with a comment stating what was done, what changed, how it was verified (commands and exit codes from the log) and anything left open. Never close with `tasks_update`. Remove the worktree (`git worktree remove <path>`).

Return the PR URL.
