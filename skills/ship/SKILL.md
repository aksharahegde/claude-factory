---
name: ship
description: Push the task branch, open the PR into the develop branch with spec link, acceptance checklist and verification log, review it, merge it when green, and write back to the task source. A PR into the base branch is opened but never merged.
argument-hint: <task key> [base]
---

# factory:ship

Stage 6 of 6. Output: a merged PR on `develop_branch` (or an open PR on `base_branch`) and a task comment. Autonomous: no human gate when the target is `develop_branch`. Merging into `base_branch` is the human's.

## 1. Preconditions (stop if any fails)

- Spec exists with the review line from `factory:review` and a verification run with `Result: pass`.
- `git status` clean on `<branch_prefix><key>`. The current branch is neither `base_branch` nor `develop_branch`.
- Target: argument 2, else `Base:` in the spec, else `develop_branch`, else `base_branch`.

## 2. Push and PR

Follow the `git-pr` skill steps (stage by name, push with `-u`, `gh pr create --base <target>`), but with this body instead of its template. Build it from the spec file, do not paraphrase:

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

## Merge danger
Door: <one-way or two-way>. One-way means migrations, data deletes, API or contract changes, anything hard to roll back.
Blast radius: <one word>. <consumers or flows affected, or none>

## Notes
<open questions from the spec, or none>
```

A criterion that is not satisfied is `- [ ]` with a reason; do not tick it to make the PR look complete. Title: Conventional Commit style, key in parentheses, for example `feat(chat): add X (AIV-123)`.

Never push to `base_branch`, never force-push.

## 3. Review and merge (target is `develop_branch` only)

Skip to step 4 when the target is `base_branch` or `auto_merge` is false: report the PR URL and stop, a human merges.

1. Review the PR itself: `gh pr diff <n>` against the spec, plus `gh pr checks <n> --watch`. Post the outcome as a PR comment (`gh pr comment`): checks result, "no blocking findings" or the findings. The `factory:review` verdict is the independent review; do not re-litigate it, only catch what changed since.
2. Merge only when all hold: checks green (or the repo has none), `factory:review` clean, risk tier is not `high`, PR has no merge conflicts. Then `gh pr merge <n> --squash --delete-branch`.
3. Any condition fails: do not merge. Tier `high` or conflicts or failing checks: leave the PR open, comment why, tell the user. Fixable (conflict, failing check): one fix attempt through `factory:build` then `factory:verify`, push, re-check. One retry only, then stop and ask.

The guard blocks `gh pr merge` unless `auto_merge` is true and the PR targets `develop_branch`.

## 4. Write back

| Source | Action |
| --- | --- |
| aivyuha | Merged: `tasks_complete` with a comment stating what was done, what changed, how it was verified (commands and exit codes from the log), the PR URL and anything left open. Not merged: `tasks_comment` with the PR URL, status stays in progress. Never close with `tasks_update`. |
| github | `gh issue comment N` with the PR URL (merge closes it via `Closes #N` only on the default branch, so close it by hand if the target is not default) |
| text | none |

## 5. Cleanup (post merge only)

Runs only after the PR is merged. Confirm first: `gh pr view <n> --json state -q .state` prints `MERGED`. Anything else (open PR, base-branch PR, `auto_merge` false, merge failed, conflicts, tier `high`): skip this whole step. Keep the worktree, branch and `.claude/factory/active` so rework and the human merge still have them, and report "cleanup deferred, PR not merged".

Run in this order, from the task worktree:

1. Bring services down and reclaim storage. Skip the docker parts when `docker` is absent.
   1. Resolve the compose project name `<proj>` before anything is removed: `docker ps -a --filter "label=com.docker.compose.project.working_dir=<worktree path>" --format '{{.Label "com.docker.compose.project"}}' | sort -u`. Empty result: fall back to the worktree directory name lowercased with characters outside `[a-z0-9_-]` removed (or `COMPOSE_PROJECT_NAME` from the worktree `.env`). If `<proj>` is shorter than 4 characters, skip the sweep in step 4 and report it: a short name could match other projects' resources.
   2. Run `commands.teardown` if non-empty.
   3. Run `docker compose -p <proj> down --volumes --rmi local --remove-orphans` from the worktree (removes containers, networks, named and anonymous volumes, locally built images). Never `--rmi all`, which would delete shared pulled images.
   4. Sweep leftovers scoped to `<proj>` only, never a global prune:
      - Volumes: `docker volume ls -q --filter "label=com.docker.compose.project=<proj>"` (exact label only, never a name-prefix match); `docker volume rm` each. A volume still in use is reported, not forced.
      - Images: `docker image ls --format '{{.Repository}}:{{.Tag}} {{.ID}}'` filtered to images labelled `com.docker.compose.project=<proj>` (exact label only, never a repository-name prefix); `docker image rm` each. Dangling layers from this branch's builds: `docker image prune -f --filter "label=com.docker.compose.project=<proj>"`.
      - Stopped containers and networks: `docker ps -aq --filter "label=com.docker.compose.project=<proj>"` and `docker network ls -q --filter "label=com.docker.compose.project=<proj>"`; remove each.
   5. Verify: `docker ps -a`, `docker volume ls` and `docker image ls` filtered to `<proj>` are all empty, and no process has the worktree as cwd (`lsof +D <worktree path>` style check on listening dev servers). Kill the pid of any leftover server. Report any resource that could not be removed, with its name, instead of hiding it.
   6. Record `Reclaimed: <n> volumes, <n> images` in the report. Resources of other projects and branches are never touched.
2. `rm -f .claude/factory/active`.
3. Leave the worktree: `cd` to the main checkout (first path of `git worktree list`).
4. `git worktree remove <path>`, `git branch -D <branch>`, `git fetch --prune`.
5. `git checkout <develop_branch>` and `git pull --ff-only`.

Local cleanup of other branches runs through `close-pr` only if the user asks.

Return the PR URL, the merge state and the final checked-out branch.
