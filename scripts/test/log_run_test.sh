#!/bin/sh
# Feeds fixture SessionEnd JSON to log-run.sh, asserts runs.jsonl contents. Run: sh scripts/test/log_run_test.sh
here=$(cd "$(dirname "$0")" && pwd)
LOG="$here/../log-run.sh"
fail=0
total=0

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unset CLAUDE_PROJECT_DIR
DATA="$TMP/data"
mkdir -p "$DATA"
OUT="$DATA/runs.jsonl"

check() { # check <name> <expected> <actual>
  total=$((total + 1))
  if [ "$2" != "$3" ]; then
    echo "FAIL: $1 (expected '$2', got '$3')"
    fail=$((fail + 1))
  fi
}

mkrepo() { # mkrepo <dir> <branch>
  mkdir -p "$1/.claude" "$1/docs/specs"
  git -C "$1" init -q -b "$2"
  git -C "$1" config user.email t@t
  git -C "$1" config user.name t
  cp "$here/../../templates/factory.json" "$1/.claude/factory.json"
  echo hi > "$1/a.txt"
  git -C "$1" add -A && git -C "$1" commit -qm init
}

write_spec() { # write_spec <dir> <key>
  mkdir -p "$(dirname "$1/docs/specs/$2-spec.md")"
  cat > "$1/docs/specs/$2-spec.md" <<SPEC
# $2: title

Risk tier: normal
Status: approved

## Problem
Result: stray
Status: stray
Rework 9: quoted prose outside Risks

## Risks / open questions
- Rework 1: missing test -> abc123
- Rework 2: bad edge -> def456
- Rework <n>: template line, not a record

## Verification log
Run 1, 2026-01-01T00:00:00Z
Result: fail
Run 2, 2026-01-02T00:00:00Z
Result: pass
Review: 2026-01-03, 2 loops, no blocking findings
SPEC
}

# run <cwd> <session_id> [data dir]: pipe SessionEnd input, print exit code.
run() {
  in=$(jq -n --arg cwd "$1" --arg s "$2" '{cwd:$cwd,session_id:$s,hook_event_name:"SessionEnd"}')
  printf '%s' "$in" | CLAUDE_PLUGIN_DATA="${3-$DATA}" sh "$LOG" >/dev/null 2>&1
  echo $?
}

lines() { [ -f "$OUT" ] && wc -l < "$OUT" | tr -d ' ' || echo 0; }

REPO="$TMP/repo"
mkrepo "$REPO" factory/AIV-9
write_spec "$REPO" AIV-9

# Criteria 1, 2: one line with all fields.
check "exit ok" 0 "$(run "$REPO" s1)"
check "one line" 1 "$(lines)"
row=$(tail -n 1 "$OUT")
check "valid json" true "$(printf '%s' "$row" | jq -e . >/dev/null 2>&1 && echo true || echo false)"
check "key" AIV-9 "$(printf '%s' "$row" | jq -r .key)"
check "repo" repo "$(printf '%s' "$row" | jq -r .repo)"
check "tier" normal "$(printf '%s' "$row" | jq -r .tier)"
check "spec_status" approved "$(printf '%s' "$row" | jq -r .spec_status)"
check "rework_loops" 2 "$(printf '%s' "$row" | jq -r .rework_loops)"
check "rework_loops is number" number "$(printf '%s' "$row" | jq -r '.rework_loops|type')"
check "verify_result latest" pass "$(printf '%s' "$row" | jq -r .verify_result)"
check "review_line" "Review: 2026-01-03, 2 loops, no blocking findings" "$(printf '%s' "$row" | jq -r .review_line)"
check "session_id" s1 "$(printf '%s' "$row" | jq -r .session_id)"
check "ts present" true "$(printf '%s' "$row" | jq -r '(.ts|length) > 0')"

# Criterion 3: same session id twice, still one line. New id appends.
check "dup exit ok" 0 "$(run "$REPO" s1)"
check "dup no append" 1 "$(lines)"
check "new session exit ok" 0 "$(run "$REPO" s2)"
check "new session appends" 2 "$(lines)"

# Empty verify_result and review_line when absent.
EMPTY="$TMP/empty"
mkrepo "$EMPTY" factory/AIV-8
printf 'Risk tier: low\nStatus: draft\n' > "$EMPTY/docs/specs/AIV-8-spec.md"
check "empty exit ok" 0 "$(run "$EMPTY" s3)"
row=$(tail -n 1 "$OUT")
check "empty verify" "" "$(printf '%s' "$row" | jq -r .verify_result)"
check "empty review" "" "$(printf '%s' "$row" | jq -r .review_line)"
check "zero rework" 0 "$(printf '%s' "$row" | jq -r .rework_loops)"
check "empty appended" 3 "$(lines)"

# Criterion 4: no-op cases exit 0 and write nothing.
before=$(lines)
PLAIN="$TMP/plain"; mkdir -p "$PLAIN"; git -C "$PLAIN" init -q -b factory/AIV-7
check "no factory.json" 0 "$(run "$PLAIN" s4)"
OTHER="$TMP/other"; mkrepo "$OTHER" feat; write_spec "$OTHER" AIV-6
check "non factory branch" 0 "$(run "$OTHER" s5)"
NOSPEC="$TMP/nospec"; mkrepo "$NOSPEC" factory/AIV-5
check "spec missing" 0 "$(run "$NOSPEC" s6)"
check "plugin data unset" 0 "$(in=$(jq -n --arg cwd "$REPO" '{cwd:$cwd,session_id:"s7"}'); printf '%s' "$in" | env -u CLAUDE_PLUGIN_DATA sh "$LOG" >/dev/null 2>&1; echo $?)"
NOJQ="$TMP/nojq"; mkdir -p "$NOJQ"
for t in sh git dirname cat; do ln -s "$(command -v $t)" "$NOJQ/$t"; done
in=$(jq -n --arg cwd "$REPO" '{cwd:$cwd,session_id:"s8"}')
printf '%s' "$in" | CLAUDE_PLUGIN_DATA="$DATA" PATH="$NOJQ" "$(command -v sh)" "$LOG" >/dev/null 2>&1
check "jq missing" 0 "$?"
check "no-op wrote nothing" "$before" "$(lines)"

# Unsafe branch key and placeholder result.
UNSAFE="$TMP/unsafe"; mkrepo "$UNSAFE" factory/a/b; write_spec "$UNSAFE" a/b
check "unsafe key exit" 0 "$(run "$UNSAFE" s11)"
PH="$TMP/ph"; mkrepo "$PH" factory/AIV-4
printf 'Risk tier: low\n## Verification log\nResult: pass | fail\n' > "$PH/docs/specs/AIV-4-spec.md"
check "placeholder exit" 0 "$(run "$PH" s12)"
check "placeholder verify empty" "" "$(tail -n 1 "$OUT" | jq -r .verify_result)"
check "unsafe key not logged" 0 "$(grep -c 'a/b' "$OUT")"
# Case and markdown in Result are normalized.
UP="$TMP/up"; mkrepo "$UP" factory/AIV-3
printf 'Risk tier: low\n## Verification log\nResult: **PASS**\n' > "$UP/docs/specs/AIV-3-spec.md"
run "$UP" s13 >/dev/null
check "PASS normalized" pass "$(tail -n 1 "$OUT" | jq -r .verify_result)"
# Corrupt line does not defeat dedup.
printf 'garbage{\n' >> "$OUT"
n=$(lines); run "$PH" s12 >/dev/null
check "dedup survives corrupt line" "$n" "$(lines)"

# Criterion 5: malformed input and unwritable data dir never block.
printf 'not json' | CLAUDE_PLUGIN_DATA="$DATA" sh "$LOG" >/dev/null 2>&1
check "malformed input" 0 "$?"
printf '' | CLAUDE_PLUGIN_DATA="$DATA" sh "$LOG" >/dev/null 2>&1
check "empty input" 0 "$?"
printf '\0\1garbage' > "$REPO/docs/specs/AIV-9-spec.md"
check "binary spec" 0 "$(run "$REPO" s9)"
check "unwritable data dir" 0 "$(run "$REPO" s10 /dev/null/nope)"

check "runs.jsonl not group or world readable" "" "$(find "$OUT" \( -perm -g+r -o -perm -o+r \) -print 2>/dev/null)"

echo "log_run_test: $((total - fail))/$total passed"
[ "$fail" -eq 0 ]
