# Changelog

## 2026-12-18

_The PreToolUse guard now inspects every command segment, protects reads and Bash writes, and the Stop check and commit scan no longer trust repo-controlled input._

**Fix: Inspect every command segment and unwrap nested shells (#9)**
- The guard matched only the first `git push` in the raw command string. `bash -c "git push origin main"`, `git push a; git push origin main`, `git push --mirror`, `/bin/rm -rf`, `rm -rf ../..` and `curl | python3` all returned exit 0 (allowed) in the VAPT audit (finding F1).
- `scripts/split.awk` splits a command on `;`, `&`, `|`, parentheses and newlines outside quotes, strips quotes and `env`/`sudo`/path prefixes, skips heredoc bodies, and re-inspects `sh -c`, `eval`, `$(..)`, backticks and `<(..)` payloads up to 3 levels. Unparseable or too deeply nested input is denied.
- New blocks: `git push --mirror/--delete/--prune`, recursive `rm` whose target resolves outside the repo root, `curl | interpreter`, shells that read commands from stdin, and reserved control characters.
- Follow-up fixes for `rm` and parser differentials: option arguments of `sudo`/`nice`/`env`/`timeout`, dropped substitutions, `~user`, braces, and symlinked directory targets.
- Commits: `c6a1a65`, `2acc8da`, `66c4b2d`.

**Fix: Detect wrapped shells, normalize heredoc delimiters, harden push and rm checks**
- Wrappers such as `xargs`, `find -exec`, `setsid` and `busybox` hid shells and `rm` from the guard, quoted heredoc delimiters (`E"O"F`) desynced the parser, and abbreviated push flags (`--mir`, `--del`, `-ud`) slipped past the denylist.
- `sh -c`, `eval`, `xargs` and `-exec` payloads are now found at any word position, heredoc delimiters are normalized, unterminated heredocs are denied, and `--all` and delete refspecs are blocked.
- Pushed straight to `develop`, no PR. Commit: `c5848ef`.

**Fix: Enforce protected paths for Bash writes and Read (#10)**
- Protected paths were only checked for `Edit`, `Write` and `NotebookEdit`, so `echo x > .env` or `sed -i` on `.claude/factory.json` passed (F2). That also allowed rewriting the Stop command.
- Every word of a writing segment is checked against `protected_paths`, and any segment is checked against the new `read_protected_paths` list (default `.env*`, `**/secrets/**`, `*.pem`, `*.key`). Globs are expanded and each match checked.
- `Read` is added to the hook matcher and `templates/settings.deny.json` gains edit and redirect deny rules.
- Known gaps: writes through interpreters (`python -c`) and names built at run time are not detected.
- Commit: `4286a41`.

**Fix: Run the Stop command only for a trusted factory.json (#10)**
- The Stop hook ran `commands[stop_check]` with `sh -c` from whatever `.claude/factory.json` the checkout contained, so a cloned repo could execute code on every turn (F4).
- `scripts/trust.sh` records the file's sha256 in `${CLAUDE_PLUGIN_DATA}/trusted.json`, outside the repo. The user runs it through `/factory:trust` with the `!` prefix, and the guard refuses it from the agent. The check hashes and reads the command from one snapshot and skips when the hash differs or when `.claude/factory/active` is tracked by git.
- Required after upgrade: run `/factory:trust` once per repo, and again after every `factory.json` change.
- Commits: `b2b77dd`, `35cb58e`.

**Fix: Scan commits with a shared secret scanner and pre-commit hook (#10)**
- The commit scan knew three patterns, ran only when the guard recognized `git commit`, and failed open on git errors (F3).
- `scripts/secret-scan.sh` covers AWS, GitHub, Slack, Google and Stripe keys, JWTs and private-key headers, ignores textconv and external diff drivers, runs `gitleaks` when installed, and fails closed. `scripts/install-hooks.sh` installs it as a git `pre-commit` hook without overwriting a foreign hook. The guard scans both the staged and the working-tree diff.
- Commits: `2bf8dbc`, `35cb58e`.

**Fix: Validate config values and find factory.json in any parent directory (#10)**
- Branch names and `protected_paths` entries went into regexes and `case` patterns unchecked (F5), and a missing `jq` failed closed only when `CLAUDE_PROJECT_DIR` was set (F6).
- Config values with characters outside a plain name or glob are rejected, the repo root is resolved by walking up from the cwd (outermost config wins, so a nested file cannot shadow it), and a missing `jq` is denied in any directory with a `.claude/factory.json` above it.
- Known gap: the outermost-wins rule trusts every ancestor directory. Stopping the walk at `$HOME` or checking ownership is a possible follow-up.
- Commits: `c4d40fa`, `2c09c40`.

**Fix: Harden rm globs, log permissions and ship cleanup matching (#10)**
- `rm` globs are denied in non-final path components or when they start with a dot or bracket. `runs.jsonl` is created with `umask 077`. `factory:ship` cleanup matches Docker volumes and images by the exact compose label only and skips the sweep for project names shorter than 4 characters (F8, F9).
- Commit: `4a4a6b3`.

**Docs: Describe the guard as best-effort**
- `README.md` now states the guard is not a sandbox, recommends branch protection on the base branch, lists what is not covered (scripts written to disk, interpreter one-liners, TOCTOU on path checks), and documents `/factory:trust`, `secret-scan.sh` and `install-hooks.sh`.
- Commits: `2acc8da`, `4a4a6b3`.

## 2026-12-07

_The README now documents the architecture, pipeline and every command._

**Docs: Rewrite README with architecture, command reference and diagrams**
- The previous README described only the hooks. It now covers the three hooks, repository layout, the six-stage pipeline with the branch model, configuration keys, guardrails, the run log, install, quickstart, testing and troubleshooting, with Mermaid diagrams.
- Commit: `9c0c50b`.

## 2026-12-04

_Bug-fix tasks get a red-first feedback loop, and ship PRs state how risky they are to merge._

**Feature: Bug-fix feedback loop in build and merge danger in ship PR body**
- Bug-fix tasks were built with the same flow as features, so fixes could land without a reproduction. `skills/build/SKILL.md` now requires a fast failing command for the reported symptom before any hypothesis, a minimised repro, 3 to 5 ranked falsifiable hypotheses with tagged debug logs, and a regression test at a real seam.
- `skills/ship/SKILL.md` adds a "Merge danger" section to the PR body (one-way or two-way door, blast radius) so reviewers see rollback risk.
- Commit: `f3edc3c`.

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
