# factory

A Claude Code plugin that turns a repository into a small software factory: a deterministic guardrail layer plus a six-stage pipeline that takes a task from intake to a merged pull request, with a human gate only where it matters.

Version 0.4.0 · requires Claude Code plugin support · all hooks no-op unless the repo opts in.

## Contents

- [Why](#why)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [The pipeline](#the-pipeline)
- [Available commands](#available-commands)
- [Configuration](#configuration)
- [Guardrails](#guardrails)
- [Run log and retro](#run-log-and-retro)
- [Install](#install)
- [Quickstart](#quickstart)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Changelog](#changelog)

## Why

Agent runs fail in predictable ways: edits to secrets and deploy files, force-pushes, direct pushes to `main`, unbounded rework loops, and "done" claims with no evidence. `factory` addresses those with three ideas:

1. **Guardrails before autonomy.** A `PreToolUse` hook blocks dangerous tool calls; a `Stop` hook keeps the agent honest; neither runs in repos that have not opted in.
2. **The spec is the contract.** Intake, build, verify, review and ship all read the same `<spec_dir>/<key>-spec.md` file, not the conversation. That is what makes clearing context between stages safe.
3. **Evidence over claims.** `verify` records every command and exit code in the spec; `ship` refuses to merge without a passing verification run and a clean independent review.

## Architecture

Three hooks, eight scripts, nine skills, one read-only reviewer agent.

```mermaid
flowchart LR
    T["Claude tool call<br/>Bash · Edit · Write · NotebookEdit"] --> P{"PreToolUse<br/>guard.sh"}
    P -->|allow| X["tool executes"]
    P -->|"exit 2 + reason"| BL["blocked"]
    E["Turn ends"] --> C{"Stop<br/>check.sh"}
    C -->|"no .claude/factory/active"| OK["turn ends"]
    C -->|"active + stop_check green"| OK
    C -->|"active + red · max 8 blocks"| K["keep working"]
    Q["Session ends"] --> L["SessionEnd<br/>log-run.sh → runs.jsonl"]
```

| Component | Path | Role |
| --- | --- | --- |
| Plugin manifest | `.claude-plugin/plugin.json` | Name, version, author, `superpowers` dependency |
| Marketplace | `.claude-plugin/marketplace.json` | Private single-plugin marketplace (`factory-local`) |
| Hooks | `hooks/hooks.json` | Registers `PreToolUse`, `Stop`, `SessionEnd` |
| Guard | `scripts/guard.sh`, `scripts/split.awk` | Blocks protected paths, force-push, base-branch pushes/merges, unsafe commands, secret-looking commits |
| Stop check | `scripts/check.sh` | Runs `commands[stop_check]` while a factory run is active and `factory.json` is trusted |
| Trust | `scripts/trust.sh` | Records the sha256 of `factory.json` outside the repo (`${CLAUDE_PLUGIN_DATA}/trusted.json`); user-run only |
| Run log | `scripts/log-run.sh` | Appends one JSON line per session to `runs.jsonl` |
| Shared helpers | `scripts/lib.sh` | Repo-root resolution, config reads, hook cwd |
| Skills | `skills/*/SKILL.md` | `init`, `intake`, `spec`, `build`, `verify`, `review`, `ship`, `retro` |
| Reviewer agent | `agents/spec-reviewer.md` | Read-only diff-vs-spec review (`sonnet`) |
| Templates | `templates/factory.json`, `templates/settings.deny.json` | Per-repo config and deny-rule starting points |

The guard is best-effort, not a sandbox. Each Bash command is split into segments by `scripts/split.awk` (quote-aware; unwraps `sh -c`, `eval`, `$(..)`, backticks and `<(..)` up to 3 levels, strips `env`/`sudo`/path prefixes) and every segment is checked. Unparseable or too deeply nested commands, shells that read commands from stdin (heredoc, here-string, pipe, `sh -s`), and reserved control characters are denied. Recursive `rm` is checked wherever `rm` appears in a segment; targets with `$(..)`, `~user`, braces, `..` segments, or trailing-slash globs are denied, recursive `rm` with no explicit target is denied, and directory targets are resolved physically so symlinks cannot escape the repo root. Shells and `eval` are also found behind wrappers (`xargs`, `find -exec`, `setsid`, `busybox`). Path checks resolve symlinks when the hook runs and are not TOCTOU-safe. Not covered: scripts written to disk then run, and interpreter one-liners such as `python -c`. Use the `permissions.deny` rules from the settings template as a second layer and enable branch protection on the base branch. The guard fails closed when `jq` or `awk` is missing in a factory-enabled directory (a `.claude/factory.json` in the cwd or any parent), on invalid JSON, and on branch names or protected paths containing characters outside a plain name or glob. It no-ops elsewhere.

## Repository layout

```text
claude-factory/
├── .claude-plugin/
│   ├── marketplace.json
│   └── plugin.json
├── agents/
│   └── spec-reviewer.md        # read-only diff-vs-spec reviewer
├── hooks/
│   └── hooks.json              # PreToolUse · Stop · SessionEnd
├── scripts/
│   ├── guard.sh                # PreToolUse guard
│   ├── split.awk               # command splitter used by the guard
│   ├── check.sh                # Stop check
│   ├── trust.sh                # records trusted factory.json hash (user-run)
│   ├── secret-scan.sh          # secret patterns over a staged or HEAD diff
│   ├── install-hooks.sh        # installs the git pre-commit secret scan
│   ├── log-run.sh              # SessionEnd run log
│   ├── lib.sh                  # shared POSIX-sh helpers
│   └── test/
│       ├── guard_test.sh
│       ├── log_run_test.sh
│       └── secret_scan_test.sh
├── skills/
│   ├── init/SKILL.md           # bootstrap a repo
│   ├── intake/SKILL.md         # stage 1
│   ├── spec/
│   │   ├── SKILL.md            # stage 2
│   │   └── spec-template.md
│   ├── build/SKILL.md          # stage 3
│   ├── verify/SKILL.md         # stage 4
│   ├── review/SKILL.md         # stage 5
│   ├── ship/SKILL.md           # stage 6
│   ├── retro/SKILL.md          # optional
│   └── trust/SKILL.md          # /factory:trust
├── templates/
│   ├── factory.json
│   └── settings.deny.json
├── CHANGELOG.md
└── README.md
```

## The pipeline

```mermaid
flowchart TD
    I["/factory:init<br/>detect stack · propose factory.json"] --> A
    A["/factory:intake<br/>AiVyuha · GitHub · text"] --> S["/factory:spec<br/>one-file spec · risk tier"]
    S --> G1{"Gate 1<br/>human approval"}
    G1 -->|change / reject| S
    G1 -->|approve| B["/factory:build<br/>worktree + TDD"]
    B --> V["/factory:verify<br/>format · lint · typecheck · scoped tests"]
    V -->|fail| B
    V -->|pass| R["/factory:review<br/>spec-reviewer + /code-review"]
    R -->|findings · max 2 loops| B
    R -->|clean| H["/factory:ship<br/>PR → develop · merge when green"]
    H --> T["/factory:retro [N]<br/>runs.jsonl → ≤3 proposals"]
```

| Stage | Input | Output |
| --- | --- | --- |
| 1. intake | AiVyuha key, GitHub issue, or free text | Normalized task; source marked in progress |
| 2. spec | Normalized task | `<spec_dir>/<key>-spec.md` with acceptance criteria, test plan, risk tier; stops at Gate 1 |
| 3. build | Approved spec | Commits on `<branch_prefix><key>` in a worktree, TDD per task |
| 4. verify | Built branch | Filled `## Verification log`: every command, exit code, criterion coverage |
| 5. review | Verified branch | Independent verdict in the spec; at most 2 rework loops |
| 6. ship | Reviewed branch | PR into `develop_branch`, merge when checks + review are green, cleanup, task write-back |
| retro | `runs.jsonl` | At most 3 evidence-backed guardrail proposals |

### Branch model

```mermaid
flowchart LR
    M["base_branch (main)<br/>protected · humans only"] -->|"human PR"| D
    D["develop_branch (develop)<br/>agents work and merge here"] -->|"cut worktree"| W["branch_prefix + key<br/>factory/&lt;key&gt;"]
    W -->|"PR · auto-merge when green"| D
```

- `base_branch` is protected: no direct push, no local merge, no agent merge. Humans merge `develop` into it.
- `develop_branch` is where agents branch from and merge back. Set `auto_merge: false` (or `develop_branch: ""`) to require human merges.
- A PR that targets the base branch is opened but never merged by the plugin. High-risk tiers (`high`) also stop at an open PR.

### Gates and loops

- **Gate 1 (spec approval):** required for `normal` and `high` tiers. `low` tier is written and shown but may proceed without explicit approval.
- **Verification loop:** a failing command or uncovered acceptance criterion sends the run back to build; no merge until `Result: pass`.
- **Review loop:** blocking or important findings return to build, then verify, then review again. Maximum 2 loops; after that the run stops and asks.

## Available commands

| Command | Arguments | Stage | What it does |
| --- | --- | --- | --- |
| `/factory:trust` | — | Setup | Shows what the Stop hook will execute and tells the user to record the `factory.json` hash with `! sh "${CLAUDE_PLUGIN_ROOT}/scripts/trust.sh"`. The agent cannot run it. |
| `/factory:init` | — | Bootstrap | Detects stack, proposes `.claude/factory.json`, deny rules, `.worktreeinclude`, ignore lines, and a `CLAUDE.md` commands section. Writes only after approval. |
| `/factory:intake` | `<AIV-123 \| gh#45 \| free text>` | 1/6 | Normalizes the task, marks it in progress in the source, and hands off to spec. |
| `/factory:spec` | `<key>` (or empty after intake) | 2/6 | Researches read-only, drafts the one-file spec, proposes a risk tier, stops at Gate 1. |
| `/factory:build` | `<key>` | 3/6 | Creates an isolated worktree from the spec's base, runs setup, creates `.claude/factory/active`, implements via TDD. |
| `/factory:verify` | `<key>` | 4/6 | Runs format, lint, typecheck, build and scoped tests in order; logs exit codes; checks every criterion has a passing test. |
| `/factory:review` | `<key>` | 5/6 | Runs the read-only `spec-reviewer` and `/code-review` in parallel, adds `/security-review` on `high`, triages findings, loops at most twice. |
| `/factory:ship` | `<key> [base]` | 6/6 | Pushes, opens a PR into `develop` with spec link, acceptance checklist, verification log and merge-danger note; reviews the PR, squash-merges when green, cleans up Docker and the worktree, writes back to the task. |
| `/factory:retro` | `[N]` (default 10) | Optional | Groups the run log by task, finds repeated rework patterns, proposes at most 3 guardrail changes, writes nothing without per-change approval. |

## Configuration

Every repo opts in with `.claude/factory.json`. Without it all hooks immediately exit 0.

| Key | Default (template) | Meaning |
| --- | --- | --- |
| `version` | `1` | Config schema version |
| `base_branch` | `main` | Protected branch: humans only |
| `develop_branch` | `develop` | Agents branch from and PR into this |
| `auto_merge` | `true` | Allow the agent to squash-merge green PRs into `develop_branch` |
| `branch_prefix` | `factory/` | Task branch prefix; branch is `<prefix><key>` |
| `spec_dir` | `docs/specs` | Where `<key>-spec.md` lives |
| `task_source.type` | `text` | `aivyuha`, `github`, or `text` |
| `task_source.project` | — | AiVyuha project name, when used |
| `commands.setup` | `""` | One-time worktree setup (empty = not applicable) |
| `commands.format` | `""` | Format check command |
| `commands.fast_check` | `""` | Seconds-long check used by the Stop hook |
| `commands.lint` | `""` | Lint command |
| `commands.typecheck` | `""` | Typecheck command |
| `commands.test_scoped` | `""` | Must contain `{filter}`; used per test-plan row |
| `commands.test_full` | `""` | CI only; never run locally by the pipeline |
| `commands.build` | `""` | Build command |
| `commands.teardown` | `""` | Stops services started by tests (e.g. `docker compose down -v --rmi local`) |
| `protected_paths` | `.env*`, `**/secrets/**`, `*.pem`, `*.key`, `.claude/factory.json`, `.claude/settings*.json` | Any edit, Bash write or commit touching these is blocked |
| `read_protected_paths` | `.env*`, `**/secrets/**`, `*.pem`, `*.key` | Any `Read` or Bash access to these is blocked (config files stay readable) |
| `high_risk_paths` | `[]` | Paths that force risk tier `high` when changed |
| `stop_check` | `fast_check` | Name of the command the Stop hook runs |
| `parallel_lanes` | `3` | Maximum concurrent worktrees under `.claude/worktrees/` |
| `budgets.headless_max_usd` / `headless_max_turns` | `3` / `60` | Reserved; present in the template but not enforced by any skill or script yet |

Example:

```json
{
  "version": 1,
  "base_branch": "main",
  "develop_branch": "develop",
  "auto_merge": true,
  "branch_prefix": "factory/",
  "spec_dir": "docs/specs",
  "task_source": { "type": "github" },
  "commands": {
    "setup": "pnpm install --frozen-lockfile",
    "format": "pnpm format:check",
    "fast_check": "pnpm -s tsc --noEmit",
    "lint": "pnpm lint",
    "typecheck": "pnpm typecheck",
    "test_scoped": "pnpm test {filter}",
    "test_full": "",
    "build": "pnpm build",
    "teardown": ""
  },
  "protected_paths": [".env*", "**/secrets/**", "*.pem", "*.key"],
  "read_protected_paths": [".env*", "**/secrets/**", "*.pem", "*.key"],
  "high_risk_paths": ["src/auth/**", "migrations/**"],
  "stop_check": "fast_check",
  "parallel_lanes": 3
}
```

`/factory:init` fills this from detection plus the project's `CLAUDE.md`/`README.md`, then shows the proposal before writing.

## Guardrails

| Guarded action | Rule |
| --- | --- |
| Bash write (redirect, `tee`, `cp`, `mv`, `sed`, `rm`, ...) to a protected path, or any Bash/`Read` access to a `read_protected_paths` entry (`.env*`, secrets, keys) | Blocked; globs are expanded and each match checked |
| Edit/Write a protected path | Blocked; paths are canonicalized, case-insensitive, symlinks and `..` segments refused |
| `git push --force` / `-f`, `--mirror`, `--delete`, `--prune` | Blocked |
| Push to or while on `main`, `master`, or `base_branch` | Blocked; open a PR instead |
| `git merge` on a base branch | Blocked |
| `gh pr merge` | Allowed only when `auto_merge` is true **and** the PR targets `develop_branch` |
| `git reset --hard`, `git clean -f` outside a linked worktree | Blocked |
| Recursive `rm` whose target resolves outside the repo root (absolute, `~`, `..`, `.`, `$VAR`) | Blocked |
| `curl`/`wget` piped into a shell or interpreter, or run via `bash <(curl ...)` | Blocked |
| Commits staging protected files or secret-looking content | Blocked by `scripts/secret-scan.sh` (AWS, GitHub, Slack, Google, Stripe keys, JWTs, private-key headers, `sk-…`; plus `gitleaks` when installed). The same scan runs as a git `pre-commit` hook installed by `scripts/install-hooks.sh`, so it applies however `git commit` is invoked. A failed diff read blocks the commit |
| Missing or invalid `.claude/factory.json` in an enabled repo | Fails closed |

The Stop hook runs `commands[stop_check]` on every turn while `.claude/factory/active` exists, blocks up to 8 consecutive times with the output tail, and clears its counter on success. The template's `settings.deny.json` adds a second layer (`permissions.deny` for `.env`, secrets, `.pem`, force-push, `gh api *merge*`) plus an `ask` rule for `git push`.

## Run log and retro

`scripts/log-run.sh` fires on `SessionEnd`. When the session ends on `<branch_prefix><key>` with a matching spec file, it appends one JSON line to `${CLAUDE_PLUGIN_DATA}/runs.jsonl`:

```json
{"ts":"…","repo":"…","key":"AIV-123","tier":"normal","spec_status":"approved","rework_loops":1,"review_line":"Review: …, no blocking findings","verify_result":"pass","session_id":"…"}
```

- One line per session id; duplicates are skipped.
- Never blocks: always exits 0, errors go to stderr.
- Requires `jq` and `CLAUDE_PLUGIN_DATA`.

`/factory:retro [N]` groups lines by `repo` + `key` (last line wins), analyzes the most recent `N` tasks (default 10), needs at least 5, and proposes at most 3 changes of these kinds: a `CLAUDE.md` rule, a `protected_paths`/`high_risk_paths` entry, a reviewer checklist line, or a guard pattern. Every proposal needs evidence from at least 2 tasks and explicit per-change approval.

## Install

Local marketplace install, from a clone of this repo:

```bash
claude plugin marketplace add /path/to/claude-factory
claude plugin install factory@factory-local
```

Enable it per repository. Because `factory.json` commands run from hooks, only enable the plugin in repos you trust. `factory` depends on `superpowers@claude-plugins-official`; stages also reference the `git-pr`, `/code-review`, `/security-review` and `dep-vuln-scan` flows where available.

**Requirements**

| Need | Why |
| --- | --- |
| `jq` | Both hooks parse config and hook input with it |
| `git` | Worktrees, branch checks, guard |
| `gh` | GitHub task source, PR creation and merge (optional for text/AiVyuha sources) |
| `docker` | Only for the post-merge compose cleanup (optional; skipped when absent) |
| AiVyuha MCP | Only for the AiVyuha task source (optional) |

## Quickstart

```text
/factory:init                       # detect stack, approve factory.json + deny rules
/factory:trust                      # review the Stop command, then: ! sh "${CLAUDE_PLUGIN_ROOT}/scripts/trust.sh"
/factory:intake gh#45              # normalize the task, mark it in progress
/factory:spec                       # draft spec, approve at Gate 1
/clear
/factory:build DEMO-1               # isolated worktree, TDD
/factory:verify DEMO-1              # log commands + exit codes
/factory:review DEMO-1              # independent review, ≤2 rework loops
/clear
/factory:ship DEMO-1                # PR into develop, merge when green, cleanup
```

`/factory:spec` names the key (for example `gh-45`); use that key for the later stages. After enough runs, `/factory:retro` turns repeated findings into guardrail changes.

## Testing

```bash
sh scripts/test/guard_test.sh
sh scripts/test/log_run_test.sh
sh scripts/test/secret_scan_test.sh
claude plugin validate --strict .
```

The tests exercise the guard's path- and command-matching (including symlinks, `..`, case differences and `/private` aliases) and the run-log parser without touching a real repo.

## Troubleshooting

- **Nothing happens in a repo.** Expected: without `.claude/factory.json` every hook exits 0. Run `/factory:init`.
- **`factory guard: jq is not installed`.** Hooks fail closed in factory-enabled repos. Install `jq`.
- **Stop hook never blocks.** It only runs while an untracked `.claude/factory/active` exists (created by `/factory:build`), `stop_check` is non-empty, and `.claude/factory.json` is trusted. Run `/factory:trust` after reviewing the file, and again after every change to it.
- **`/factory:ship` leaves the worktree in place.** Cleanup runs only after the PR is confirmed `MERGED`; open, base-branch and high-tier PRs defer it intentionally.
- **Retro says "No run log yet".** `CLAUDE_PLUGIN_DATA` is unset or `runs.jsonl` does not exist.
- **Merge blocked by the guard.** `auto_merge` must be `true` and the PR must target `develop_branch`; base-branch merges are for humans.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
