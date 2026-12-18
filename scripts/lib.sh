# Sourced by guard.sh and check.sh. POSIX sh. Requires jq.

# fac_root <cwd>: print the repo/worktree root holding .claude/factory.json, else return 1.
# Prefers the git toplevel of cwd (so a worktree is judged on its own checkout), then CLAUDE_PROJECT_DIR.
fac_root() {
  _top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || _top=""
  for _d in "$_top" "${CLAUDE_PROJECT_DIR:-}"; do
    if [ -n "$_d" ] && [ -f "$_d/.claude/factory.json" ]; then
      printf '%s\n' "$_d"
      return 0
    fi
  done
  fac_find_up "$1"
}

# fac_find_up <dir>: OUTERMOST ancestor of <dir> (or <dir> itself) holding .claude/factory.json, so a
# config planted in a subdirectory cannot shadow the enclosing one.
fac_find_up() {
  _fd=$1
  _found=""
  while [ -n "$_fd" ] && [ "$_fd" != / ]; do
    [ -f "$_fd/.claude/factory.json" ] && _found=$_fd
    _fd=${_fd%/*}
  done
  [ -n "$_found" ] || return 1
  printf '%s\n' "$_found"
}

# fac_get <jq filter>: scalar from the config, empty when null or missing.
fac_get() {
  jq -r "$1 // empty" "$FAC_ROOT/.claude/factory.json"
}

# fac_input_cwd: cwd from the hook input JSON in $INPUT, falling back to $PWD.
fac_input_cwd() {
  _c=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
  printf '%s\n' "${_c:-$PWD}"
}

# fac_repo_key <root>: stable key for a repo across its worktrees (parent of the git common dir).
fac_repo_key() {
  _gc=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || _gc=""
  if [ -n "$_gc" ]; then dirname "$_gc"; else printf '%s\n' "$1"; fi
}

# fac_hash <file>: sha256 of a file, empty when no tool is available.
fac_hash() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 < "$1" | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum < "$1" | cut -d' ' -f1
  fi
}

# fac_trusted <root> [file]: success only when factory.json (or the snapshot <file> of it) matches the hash recorded by scripts/trust.sh.
# The store lives in CLAUDE_PLUGIN_DATA, outside the repo, so a checkout cannot vouch for itself.
fac_trusted() {
  [ -n "${CLAUDE_PLUGIN_DATA:-}" ] && [ -f "$CLAUDE_PLUGIN_DATA/trusted.json" ] || return 1
  _th=$(fac_hash "${2:-$1/.claude/factory.json}")
  [ -n "$_th" ] || return 1
  _tk=$(fac_repo_key "$1")
  [ "$(jq -r --arg k "$_tk" '.[$k] // empty' "$CLAUDE_PLUGIN_DATA/trusted.json" 2>/dev/null)" = "$_th" ]
}
