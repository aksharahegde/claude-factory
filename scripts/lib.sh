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
  return 1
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
