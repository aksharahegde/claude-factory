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
ALL=""
NL='
'
SPLIT_AWK="$(dirname "$0")/split.awk"
has() { printf '%s\n' "$CMD" | grep -Eq -- "$1"; }

in_linked_worktree() {
  _gd=$(git -C "$CWD" rev-parse --path-format=absolute --git-dir 2>/dev/null) || return 1
  _cd=$(git -C "$CWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  [ "$_gd" != "$_cd" ]
}

# collect_segments <command>: fill ALL with one simple command per line. Splits on ; & | && || and
# newlines outside quotes, strips quotes and env/sudo-style prefixes, and re-inspects the payloads of
# sh -c, eval, $(..), backticks and <(..) up to 3 levels deep. Unparseable input is denied.
collect_segments() {
  _cur=$(printf '%s' "$1" | tr '\n' '\002')
  _depth=0
  while [ -n "$_cur" ]; do
    [ "$_depth" -le 3 ] || deny "command nesting is too deep to inspect, simplify it"
    _next=""
    while IFS= read -r _item; do
      [ -n "$_item" ] || continue
      _res=$(printf '%s' "$_item" | tr '\002' '\n' | awk -f "$SPLIT_AWK") || deny "cannot parse command"
      while IFS= read -r _l <&4; do
        case "$_l" in
          S\|*) ALL="$ALL${_l#S|}$NL" ;;
          W\|*) _next="$_next${_l#W|}$NL" ;;
          E\|*) deny "cannot parse command (${_l#E|}), simplify it" ;;
        esac
      done 4<<EOF
$_res
EOF
    done <<EOF
$_cur
EOF
    _cur=$_next
    _depth=$((_depth + 1))
  done
}

check_push() {
  _push=$(printf '%s\n' "$CMD" | grep -Eo 'push([[:space:]].*)?$' | head -n 1)
  if printf '%s\n' "$_push" | grep -Eq '(^|[[:space:]])(--force[a-z-]*|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$)|[[:space:]]\+[^[:space:]]'; then
    deny "force push is blocked"
  fi
  if printf '%s\n' "$_push" | grep -Eq '(^|[[:space:]])(--m[a-z]*|--de[a-z]*|--pru[a-z]*|--for[a-z-]*|--all|-[a-zA-Z]*d[a-zA-Z]*)([[:space:]=]|$)|[[:space:]]:[^[:space:]]'; then
    deny "git push --mirror/--delete/--prune/--all or a delete refspec is blocked"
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
# ponytail: does not catch gh api .../merge, covered by the settings deny template.
check_merge() {
  [ "$(fac_get .auto_merge)" = true ] || deny "gh pr merge is blocked (auto_merge is off), merge by hand"
  _dev=$(fac_get .develop_branch)
  [ -n "$_dev" ] || deny "gh pr merge needs develop_branch in factory.json"
  _sel=""
  for _t in $(printf '%s\n' "$CMD" | grep -Eo 'pr[[:space:]]+merge([[:space:]].*)?$' | head -n 1 | sed 's/^pr[[:space:]]*merge//'); do
    case "$_t" in -*) ;; *) _sel=$_t; break ;; esac
  done
  _tgt=$(cd "$CWD" && gh pr view ${_sel:+"$_sel"} --json baseRefName -q .baseRefName 2>/dev/null </dev/null)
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

# rm_target_inside_root <word>: success only when the target resolves strictly inside the repo root.
rm_target_inside_root() {
  _a=$(printf '%s' "$1" | tr '\001' ' ')
  _home=${HOME:-/nonexistent}
  case "$_a" in
    "~"|"~/"*) _a="$_home${_a#\~}" ;;
    '$HOME'|'$HOME/'*) _a="$_home${_a#\$HOME}" ;;
    '${HOME}'|'${HOME}/'*) _a="$_home${_a#\$\{HOME\}}" ;;
  esac
  case "$_a" in "~"*|*'$'*|*'`'*|*'{'*|*'}'*) return 1 ;; esac
  case "/$_a/" in */../*) return 1 ;; esac
  _glob=0
  case "$_a" in
    *[*?[]*)
      _glob=1
      case "$_a" in */) return 1 ;; esac
      case "$_a" in /*) _def=/ ;; *) _def=. ;; esac
      _pre=${_a%%[*?[]*}
      case "$_pre" in */) _a=${_pre%/} ;; *) _a=${_pre%/*} ;; esac
      [ -n "$_a" ] || _a=$_def
      ;;
  esac
  case "$_a" in /*) ;; *) _a="$CWD/$_a" ;; esac
  _c=$(canon_path "$_a")
  if [ -d "$_c" ]; then
    _c=$(cd "$_c" 2>/dev/null && pwd -P) || return 1
  fi
  _alt=${FAC_ROOT#/private}
  case "$_c" in
    "$FAC_ROOT"|"$_alt") [ "$_glob" = 1 ] && return 0; return 1 ;;
    "$FAC_ROOT"/*|"$_alt"/*) return 0 ;;
  esac
  return 1
}

check_rm() {
  _rr=0
  _rt=""
  _rend=0
  _rfound=0
  set -f
  for _rw in $CMD; do
    if [ "$_rfound" = 0 ]; then
      case "$_rw" in rm|*/rm) _rfound=1 ;; esac
      continue
    fi
    if [ "$_rend" = 0 ]; then
      case "$_rw" in
        --) _rend=1; continue ;;
        --recursive) _rr=1; continue ;;
        --*) continue ;;
        -*[rR]*) _rr=1; continue ;;
        -*) continue ;;
      esac
    fi
    _rt="$_rt $_rw"
  done
  if [ "$_rr" = 1 ]; then
    [ -n "$_rt" ] || { set +f; deny "recursive rm without explicit targets (stdin or xargs) is blocked"; }
    for _rw in $_rt; do
      rm_target_inside_root "$_rw" || { set +f; deny "recursive rm target '$_rw' is outside the repo root or unresolvable"; }
    done
  fi
  set +f
}

check_segment() {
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
  has '(^|[[:space:]])([^[:space:]]*/)?rm([[:space:]]|$)' && check_rm
  return 0
}

check_bash() {
  command -v awk >/dev/null 2>&1 || deny "awk is not installed"
  _orig=$CMD
  if printf '%s' "$CMD" | LC_ALL=C grep -q "$(printf '[\001\002\034]')"; then
    deny "command contains reserved control characters"
  fi
  has '(curl|wget)[^|;&]*\|[[:space:]]*(sudo[[:space:]]+)?(sh|bash|zsh|dash|ksh|python[0-9.]*|perl|ruby|node)([[:space:]]|$)' \
    && deny "piping a download into a shell or interpreter"
  has '(^|[[:space:];&|(])(sh|bash|zsh|dash|ksh|source|\.)[[:space:]]+<\([[:space:]]*(curl|wget)' \
    && deny "running a download through process substitution"
  collect_segments "$CMD"
  while IFS= read -r _sg <&3; do
    [ -n "$_sg" ] || continue
    CMD=$_sg
    check_segment
  done 3<<EOF
$ALL
EOF
  CMD=$_orig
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
