# Changelog

## 2026-11-19

_Ship cleanup now reclaims Docker storage left behind by merged task worktrees._

**Fix: Remove branch Docker volumes and images on cleanup (#5)**
- Post-merge teardown only stopped containers, so named volumes and locally built images from every worktree piled up on disk.
- `skills/ship/SKILL.md` step 5.1 resolves the compose project name before teardown, then runs `docker compose -p <proj> down --volumes --rmi local --remove-orphans`.
  - Leftover volumes, images, containers and networks are swept by project scope only. No global prune and no `--rmi all`, so shared pulled images stay.
  - Remaining resources are verified and any that cannot be removed are reported by name.
- `skills/init/SKILL.md` and `skills/verify/SKILL.md` teardown examples now include `--rmi local`.
- Commit: `4ddaff1`.
- Known gap: cleanup only runs after a merged PR. Abandoned or unmerged worktrees still leave their volumes and images.

## 2026-11-18

_Factory gains a base/develop branch model and a safer, merge-gated cleanup after ship._

**Feature: Base/develop branch model with autonomous PR merge (#2)**
- Task PRs previously had a single target. `base_branch` and `develop_branch` are now separate config keys and `auto_merge` allows the factory to merge into `develop_branch` without a human gate.
- Merging into `base_branch` stays a human action, enforced by the guard.
- Commit: `cf9dab3`.

**Fix: Tear down services and return to develop after ship (#3)**
- Test servers and containers outlived a shipped task and the session stayed on the task branch.
- Ship now runs `commands.teardown`, removes the worktree and branch, and checks out `develop_branch`.
- Commit: `92eb9d8`.

**Fix: Run cleanup only after the PR is merged**
- Cleanup ran even when the PR stayed open, removing the worktree that rework or a human merge still needed.
- Step 5 now confirms `gh pr view <n> --json state` is `MERGED` and otherwise reports "cleanup deferred, PR not merged".
- Commit: `da81742`.

## 2026-11-16

_Initial factory plugin: guard, stop check, pipeline skills and the run log._

**Feature: Factory plugin phase 1 (guard, stop check, init skill)**
- Adds `scripts/guard.sh`, the stop check and the `init` skill.
- Commit: `31ccb70`.

**Fix: Guard path handling**
- Protected-path checks could be bypassed through symlinks, `..` segments, case differences or `/private` aliases of root-anchored paths.
- Paths are canonicalized once, matched case-insensitively, symlink edits are refused and the deepest existing ancestor of new files is resolved. Factory config files are protected.
- Commits: `cee0d05`, `c6ec43b`, `594608e`, `4390313`.

**Feature: Pipeline skills and spec-reviewer agent**
- Adds `intake`, `spec`, `build`, `verify`, `review` and `ship` skills plus the read-only `spec-reviewer` agent.
- Commit: `067760a`.

**Feature: SessionEnd run log and retro skill (#1)**
- Adds `scripts/log-run.sh` with tests, registers the SessionEnd hook and adds the `retro` skill that reads `runs.jsonl` and proposes guardrail changes.
- Follow-up fixes: parsing scoped to spec sections, key validation, robust dedup, exact section match, normalized `Result`, retro counts tasks instead of log lines.
- Commits: `cb73cc9`, `dcbd8ff`, `efb2ed4`, `d82825c`, `8a85e71`, `2bc7020`, `cfb76e7`.

**Docs: Version bumps and pipeline docs**
- Bumped to 0.2.0 and 0.3.0, documented the pipeline skills and run log in `README.md`.
- Commits: `a1494b6`, `efb2ed4`.
