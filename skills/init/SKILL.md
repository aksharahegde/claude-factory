---
name: init
description: Bootstrap the factory in the current repo. Detects the stack, proposes .claude/factory.json plus guardrail settings, shows a diff, and writes only after approval.
disable-model-invocation: true
---

# factory:init

Set up this repo for the factory. Write nothing until the user approves the proposal.

## 1. Detect

Run read-only checks from the repo root:

- Stack markers: `package.json` plus a lockfile (`pnpm-lock.yaml`, `yarn.lock`, `package-lock.json`, `bun.lock`), `Cargo.toml`, `pyproject.toml` / `uv.lock` / `requirements.txt`, `go.mod`, `Makefile`, `justfile`. Monorepos: check one level down (`apps/*`, `packages/*`, `crates/*`).
- Existing `CLAUDE.md` / `README.md`: documented test, lint, build commands and any rule about running tests (for example "never run the full suite", `nice`, job limits). Documented rules win over presets. Copy their flags into the commands.
- Base branch (protected, humans only): `git symbolic-ref --short refs/remotes/origin/HEAD`, else `main`. Develop branch (agents work and merge here): `develop` if it exists (local or `origin/develop`), else propose creating it from base and ask. Set `develop_branch` to `""` and `auto_merge` to `false` if the user declines.
- Existing `.claude/factory.json`: if present, show a diff against the proposal and ask before changing anything.
- Task source: AiVyuha MCP tools available means `{"type":"aivyuha","project":"<name>"}`; a GitHub remote means `github`; otherwise `text`.

Greenfield repo (no markers): ask which stack, use the preset, suggest the minimal test runner. Do not scaffold the app.

## 2. Presets

Start from `${CLAUDE_PLUGIN_ROOT}/templates/factory.json`, fill `commands` from detection. Use a preset only for what detection and docs did not give. An empty string means not applicable.

| Stack | setup | fast_check | lint | typecheck | test_scoped |
| --- | --- | --- | --- | --- | --- |
| Node, pnpm | `pnpm install --frozen-lockfile` | `pnpm -s tsc --noEmit` (or the project's typecheck script) | `pnpm lint` | `pnpm typecheck` | `pnpm test {filter}` |
| Node, npm | `npm ci` | `npx tsc --noEmit` | `npm run lint` | `npm run typecheck` | `npm test -- {filter}` |
| Rust, cargo | `cargo fetch` | `cargo check` | `cargo clippy` | `` | `cargo test {filter}` |
| Python, uv | `uv sync` | `uv run ruff check .` | `uv run ruff check .` | `uv run mypy .` | `uv run pytest -k {filter}` |
| Go | `go mod download` | `go build ./...` | `go vet ./...` | `` | `go test ./... -run {filter}` |

Rules:

- `stop_check` names a command that finishes in seconds. If `fast_check` would be slow (large Rust workspace), narrow it to one package and wrap in `nice -n 15` with a job limit when CLAUDE.md asks for it.
- `teardown` stops anything the test run starts (for example `docker compose down -v --rmi local --remove-orphans`, which also drops volumes and locally built images). Fill it when the project has a compose file or long-running dev server; empty otherwise.
- `test_scoped` must contain `{filter}`. `test_full` stays empty unless the user wants it, and it is for CI only.
- `protected_paths` always includes `.env*`, `**/secrets/**`, `*.pem`, `*.key`. Add lockfiles of other ecosystems, applied migrations, deploy credentials found in the repo.
- `high_risk_paths`: propose paths for auth, payments, migrations, crypto, infra, permissions, MCP or agent tool surfaces found by listing top-level directories. Leave empty rather than guess.

## 3. Propose

Show the user, in one message:

1. The full `.claude/factory.json` (or a diff if one exists).
2. `.claude/settings.json` additions from `${CLAUDE_PLUGIN_ROOT}/templates/settings.deny.json` (`permissions.deny` and `permissions.ask`), merged into any existing file without removing entries.
3. `.worktreeinclude` with gitignored files worktrees need (for example `.env.local`), only if such files exist.
4. `.gitignore` lines for `.claude/worktrees/` and `.claude/factory/` if missing.
5. A short "Commands" section for `CLAUDE.md`, only if the project has none.
6. A git `pre-commit` secret scan: `sh "${CLAUDE_PLUGIN_ROOT}/scripts/install-hooks.sh"` (never overwrites a hook it does not manage; uses `gitleaks` too when installed).

Say what each item does in one line. Ask: apply all, apply some, or edit first.

## 4. Apply

After approval, write exactly what was approved. Validate: `jq -e . .claude/factory.json` and the same for `.claude/settings.json`. Report the files written. Remind the user:

- Enable the plugin for this repo only if they trust the repo, since `factory.json` commands run from hooks.
- The Stop check stays off until the user records trust: run `/factory:trust` after reviewing `.claude/factory.json`, and again after any change to it.
- The Stop check only fires while `.claude/factory/active` exists (created by the build stage).
- Global deny rules in `~/.claude/settings.json` are the user's call; the template is the same file.
