---
name: build
description: Implement an approved spec in an isolated worktree branch using TDD, keeping the Stop check green. Refuses to run on an unapproved spec.
argument-hint: <task key>
---

# factory:build

Stage 3 of 6. Input: `<spec_dir>/<key>-spec.md` with `Status: approved` (or tier `low`). Output: commits on `<branch_prefix><key>` in a worktree.

## 1. Preconditions (stop if any fails)

- Spec file exists and says `Status: approved`. Tier `normal` or `high` without approval: refuse and point to `/factory:spec`. Never edit the status line yourself to get past this.
- Working tree is clean (`git status --porcelain` empty), or the user says to carry the changes.
- Count lanes: `git worktree list` entries under `.claude/worktrees/` must be below `parallel_lanes`. At the cap, stop and ask.

## 2. Isolate

If the current directory is already the worktree for `<branch_prefix><key>` (the session was started with `claude -w`), stay. Otherwise invoke `superpowers:using-git-worktrees` to create one from `Base:` in the spec, which is `develop_branch` unless the user named another source branch. Never branch from `base_branch` or from the current branch by default. Fetch first (`git fetch origin <base-of-spec>`) and branch from `origin/<Base:>`. Branch name: `<branch_prefix><key>`.

In the worktree:

1. Run `commands.setup` once if non-empty. Empty means not applicable; say so.
2. Create the run marker: `mkdir -p .claude/factory && touch .claude/factory/active`. The Stop hook now runs `commands[stop_check]` each turn.

## 3. Build

Follow `superpowers:test-driven-development` for each Task in order:

1. Write the test named in the Test plan, run its scoped command, see it fail for the right reason.
2. Write the minimum code, run again, see it pass.
3. Commit with a Conventional Commit message. One logical change per commit.

Project rules from `CLAUDE.md` win: scoped tests only, `nice` and job limits, version bump manifests, no full suite. Use the exact scoped commands from the spec; never run `commands.test_full`.

Parallel tasks: only those the spec marks `[parallel]`. Dispatch one implementer subagent per task with worktree isolation based on the task branch (`superpowers:dispatching-parallel-agents`), then merge their branches sequentially into the task branch and re-run the scoped tests once on the merged result.

## 4. Boundaries

- Touch only files the Approach lists, plus files a task clearly needs. A needed file outside the list: note it in the spec's Risks section and continue only if it is not in `protected_paths`. A protected path is blocked by the guard; stop and ask the user.
- Do not push, open a PR, or touch the task status here.
- Blocked means: a criterion cannot be tested as written, a fix needs a protected path, or the spec is wrong. Stop and ask; do not widen scope silently.

Finish by telling the user: next is `/factory:verify <key>`.
