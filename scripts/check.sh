#!/bin/sh
# Stop hook. Runs commands[stop_check] (fast command only) while a factory run is active.
# Active = .claude/factory/active exists in the current worktree. Otherwise exit 0.
# Exit 2 with the output tail keeps Claude working. The harness caps consecutive blocks at 8.

. "$(dirname "$0")/lib.sh"

INPUT=$(cat)
command -v jq >/dev/null 2>&1 || exit 0

CWD=$(fac_input_cwd)
FAC_ROOT=$(fac_root "$CWD") || exit 0
STATE="$FAC_ROOT/.claude/factory"
[ -f "$STATE/active" ] || exit 0

jq -e . "$FAC_ROOT/.claude/factory.json" >/dev/null 2>&1 || {
  echo "factory check: .claude/factory.json is not valid JSON" >&2
  exit 2
}

NAME=$(fac_get .stop_check)
[ -n "$NAME" ] || exit 0
CMD=$(jq -r --arg n "$NAME" '.commands[$n] // empty' "$FAC_ROOT/.claude/factory.json")
if [ -z "$CMD" ]; then
  echo "factory check: commands.$NAME is empty, stop check skipped (not applicable)" >&2
  exit 0
fi

OUT=$(cd "$FAC_ROOT" && sh -c "$CMD" 2>&1 </dev/null)
RC=$?

if [ "$RC" -eq 0 ]; then
  rm -f "$STATE/stop-blocks"
  exit 0
fi

N=$(cat "$STATE/stop-blocks" 2>/dev/null || echo 0)
N=$((N + 1))
echo "$N" > "$STATE/stop-blocks"
{
  echo "factory check: '$NAME' failed (exit $RC), block $N. Fix and retry. Command: $CMD"
  [ "$N" -ge 8 ] && echo "factory check: block cap (8) reached, harness will let the turn end"
  printf '%s\n' "$OUT" | tail -n 60
} >&2
exit 2
