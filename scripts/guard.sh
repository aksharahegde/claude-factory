#!/bin/sh
# PreToolUse guard. Reads hook JSON on stdin. Exit 2 with a reason on stderr blocks the call.
# No-op (exit 0) when the repo has no .claude/factory.json.
# ponytail: regex-based, misses exotic quoting; deny rules in settings are the second layer.

. "$(dirname "$0")/lib.sh"

deny() {
  echo "factory guard: $1" >&2
  exit 2
}

INPUT=$(cat)

if ! command -v jq >/dev/null 2>&1; then
  # Cannot parse input. Fail closed only for factory-enabled projects.
  [ -f "${CLAUDE_PROJECT_DIR:-/nonexistent}/.claude/factory.json" ] && deny "jq is not installed"
  exit 0
fi

CWD=$(fac_input_cwd)
FAC_ROOT=$(fac_root "$CWD") || exit 0
CFG="$FAC_ROOT/.claude/factory.json"
jq -e . "$CFG" >/dev/null 2>&1 || deny "$CFG is not valid JSON"

hit() { case "$1" in $2) return 0 ;; esac; return 1; }

# canon_path <path>: absolute, lexically normalized (no ., .., //), parent dir resolved physically.
canon_path() {
  case "$1" in /*) _in=$1 ;; *) _in="$CWD/$1" ;; esac
  _out=""
  _oldifs=$IFS
  IFS=/
  set -f
  for _seg in $_in; do
    case "$_seg" in
      ""|.) ;;
      ..) _out=${_out%/*} ;;
      *) _out="$_out/$_seg" ;;
    esac
  done
  set +f
  IFS=$_oldifs
  _out=${_out:-/}
  # Resolve the deepest existing ancestor physically, then re-append the not-yet-existing tail,
  # so a symlinked ancestor of a new file is still seen for what it points to.
  _rest=${_out##*/}
  _dir=${_out%/*}
  while [ -n "$_dir" ] && [ ! -d "$_dir" ]; do
    _rest="${_dir##*/}/$_rest"
    _dir=${_dir%/*}
  done
  if [ -n "$_dir" ]; then
    _dir=$(cd "$_dir" && pwd -P) && _out="${_dir%/}/$_rest"
  fi
  printf '%s\n' "$_out"
}

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# protected_match <path>: print the first protected_paths pattern the path matches.
# Matching is case-insensitive (macOS default filesystem) and done on the canonical path.
# Takes an ABSOLUTE path only: callers resolve relative paths against their own base (CWD or FAC_ROOT).
protected_match() {
  _p=$(canon_path "$1")
  # git reports physical roots (/private/var/...) while tool paths may be logical (/var/...).
  _alt=${FAC_ROOT#/private}
  case "$_p" in
    "$FAC_ROOT"/*) _rel=${_p#"$FAC_ROOT"/} ;;
    "$_alt"/*) _rel=${_p#"$_alt"/} ;;
    *) _rel=$_p ;;
  esac
  _rel=$(lower "$_rel")
  _base=${_rel##*/}
  jq -r '(.protected_paths // [])[]' "$CFG" | while IFS= read -r _pat; do
    _g=$(lower "$(printf '%s' "$_pat" | sed 's/\*\*/*/g')")
    if hit "$_rel" "$_g" || hit "/$_rel" "$_g" || hit "$_base" "$_g"; then
      printf '%s\n' "$_pat"
      break
    fi
  done
}

check_path() {
  [ -n "$1" ] || return 0
  case "$1" in /*) _abs=$1 ;; *) _abs="$CWD/$1" ;; esac
  # A '..' segment could climb out of a symlinked directory after lexical collapsing: refuse outright.
  case "/$_abs/" in */../*) deny "$1 contains a '..' segment, use a direct path" ;; esac
  _canon=$(canon_path "$_abs")
  # Parent dirs are resolved physically by canon_path; refuse a symlink as the final component
  # since its target cannot be judged against the patterns.
  [ -L "$_canon" ] && deny "$1 is a symlink, edit its target directly"
  _m=$(protected_match "$_canon")
  [ -z "$_m" ] || deny "$1 matches protected path '$_m'"
}

GIT='git([[:space:]]+(-C|-c)[[:space:]]+[^[:space:]]+)*'
START='(^|[;&|[:space:](])'
CMD=""
has() { printf '%s\n' "$CMD" | grep -Eq -- "$1"; }

in_linked_worktree() {
  _gd=$(git -C "$CWD" rev-parse --path-format=absolute --git-dir 2>/dev/null) || return 1
  _cd=$(git -C "$CWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  [ "$_gd" != "$_cd" ]
}

check_push() {
  _push=$(printf '%s\n' "$CMD" | grep -Eo 'push([[:space:]].*)?$' | head -n 1 | sed 's/[;&|].*//')
  if printf '%s\n' "$_push" | grep -Eq '(^|[[:space:]])(--force[a-z-]*|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$)|[[:space:]]\+[^[:space:]]'; then
    deny "force push is blocked"
  fi
  _base=$(fac_get .base_branch | sed 's/[.]/\\./g')
  _names='main|master'
  [ -n "$_base" ] && _names="$_names|$_base"
  if printf '%s\n' "$_push" | grep -Eq "(^|[[:space:]:/])($_names)([[:space:]]|\$)"; then
    deny "push to a base/main branch is blocked, open a PR instead"
  fi
  _cur=$(git -C "$CWD" branch --show-current 2>/dev/null)
  _basename=$(fac_get .base_branch)
  case "$_cur" in
    main|master) deny "git push while on '$_cur' is blocked" ;;
    "") ;;
    *) [ "$_cur" = "$_basename" ] && deny "git push while on base '$_cur' is blocked" ;;
  esac
}

# check_merge: gh pr merge is allowed only when auto_merge is on and the PR targets develop_branch.
# ponytail: does not catch `gh api .../merge`, covered by the settings deny template.
check_merge() {
  [ "$(fac_get .auto_merge)" = true ] || deny "gh pr merge is blocked (auto_merge is off), merge by hand"
  _dev=$(fac_get .develop_branch)
  [ -n "$_dev" ] || deny "gh pr merge needs develop_branch in factory.json"
  _sel=""
  for _t in $(printf '%s\n' "$CMD" | grep -Eo 'pr[[:space:]]+merge([[:space:]].*)?$' | head -n 1 | sed 's/[;&|].*//; s/^pr[[:space:]]*merge//'); do
    case "$_t" in -*) ;; *) _sel=$_t; break ;; esac
  done
  _tgt=$(cd "$CWD" && gh pr view ${_sel:+"$_sel"} --json baseRefName -q .baseRefName 2>/dev/null)
  [ -n "$_tgt" ] || deny "cannot resolve the PR target branch, merge by hand"
  [ "$_tgt" = "$_dev" ] || deny "gh pr merge only allowed into '$_dev' (PR targets '$_tgt'), a human merges into base"
}

check_commit() {
  _ref=--cached
  has '[[:space:]]-[a-zA-Z]*a[a-zA-Z]*([[:space:]]|$)|--all' && _ref=HEAD
  _names=$(git -C "$CWD" diff $_ref --name-only 2>/dev/null)
  while IFS= read -r _n; do
    [ -n "$_n" ] || continue
    _m=$(protected_match "$FAC_ROOT/$_n")
    [ -z "$_m" ] || deny "commit includes $_n which matches protected path '$_m'"
  done <<EOF
$_names
EOF
  if git -C "$CWD" diff $_ref -U0 2>/dev/null | grep -E '^\+' | grep -Eq 'AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sk-[A-Za-z0-9_-]{20,}'; then
    deny "commit contains something that looks like a secret"
  fi
}

check_bash() {
  has "$START$GIT"'[[:space:]]+push([[:space:]]|$)' && check_push
  has "$START$GIT"'[[:space:]]+commit([[:space:]]|$)' && check_commit
  has "${START}gh[[:space:]]+pr[[:space:]]+merge([[:space:]]|$)" && check_merge
  if has "$START$GIT"'[[:space:]]+merge([[:space:]]|$)'; then
    _cur=$(git -C "$CWD" branch --show-current 2>/dev/null)
    case "$_cur" in
      main|master) deny "git merge while on '$_cur' is blocked" ;;
      *) [ -n "$_cur" ] && [ "$_cur" = "$(fac_get .base_branch)" ] && deny "git merge while on base '$_cur' is blocked" ;;
    esac
  fi
  if ! in_linked_worktree; then
    has "$START$GIT"'[[:space:]]+reset[[:space:]][^;&|]*--hard' && deny "git reset --hard outside a worktree"
    has "$START$GIT"'[[:space:]]+clean[[:space:]][^;&|]*(-[a-zA-Z]*f|--force)' && deny "git clean -f outside a worktree"
  fi
  has "${START}rm[[:space:]]+(-[a-zA-Z-]+[[:space:]]+)*-[a-zA-Z]*[rR][a-zA-Z]*[[:space:]]+(-[a-zA-Z-]+[[:space:]]+)*(/|~|\\\$HOME)" \
    && deny "rm -rf on an absolute or home path"
  has '(curl|wget)[^|;&]*\|[[:space:]]*(sudo[[:space:]]+)?(sh|bash|zsh)([[:space:]]|$)' \
    && deny "piping a download into a shell"
  return 0
}

TOOL=$(printf '%s' "$INPUT" | jq -r '.tool_name // empty')
case "$TOOL" in
  Edit|Write|NotebookEdit)
    check_path "$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"
    ;;
  Bash)
    CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty')
    check_bash
    ;;
esac
exit 0
