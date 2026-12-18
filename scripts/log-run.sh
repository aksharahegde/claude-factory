#!/bin/sh
# SessionEnd hook. Appends one JSON line per session to ${CLAUDE_PLUGIN_DATA}/runs.jsonl
# for sessions ending on a factory branch with a spec file. Never blocks: always exit 0.

. "$(dirname "$0")/lib.sh"

command -v jq >/dev/null 2>&1 || exit 0
[ -n "${CLAUDE_PLUGIN_DATA:-}" ] || exit 0

INPUT=$(cat 2>/dev/null) || exit 0
printf '%s' "$INPUT" | jq -e . >/dev/null 2>&1 || { echo "factory log-run: hook input is not JSON" >&2; exit 0; }

CWD=$(fac_input_cwd)
FAC_ROOT=$(fac_root "$CWD") || exit 0
jq -e . "$FAC_ROOT/.claude/factory.json" >/dev/null 2>&1 || { echo "factory log-run: factory.json is not valid JSON" >&2; exit 0; }

PREFIX=$(fac_get .branch_prefix)
SPEC_DIR=$(fac_get .spec_dir)
[ -n "$PREFIX" ] && [ -n "$SPEC_DIR" ] || exit 0

BRANCH=$(git -C "$FAC_ROOT" symbolic-ref --short -q HEAD) || exit 0
case "$BRANCH" in "$PREFIX"?*) KEY=${BRANCH#"$PREFIX"} ;; *) exit 0 ;; esac
# Key becomes a file name: no slashes or dot segments.
case "$KEY" in *[!A-Za-z0-9._-]*|.|..|*..*) echo "factory log-run: unsafe key '$KEY'" >&2; exit 0 ;; esac

SPEC="$FAC_ROOT/$SPEC_DIR/$KEY-spec.md"
[ -f "$SPEC" ] || exit 0

SID=$(printf '%s' "$INPUT" | jq -r '.session_id // empty')
[ -n "$SID" ] || { echo "factory log-run: no session_id in input" >&2; exit 0; }

OUT="$CLAUDE_PLUGIN_DATA/runs.jsonl"
umask 077
mkdir -p "$CLAUDE_PLUGIN_DATA" 2>/dev/null
# Fixed-string match on the compact record (jq -c); survives a corrupt line elsewhere in the file.
SIDJ=$(printf '%s' "$SID" | jq -R .)
if [ -f "$OUT" ] && grep -qF "\"session_id\":$SIDJ" "$OUT" 2>/dev/null; then
  exit 0
fi

# Spec fields. tr strips NULs so a binary spec cannot break the pipeline.
TEXT=$(tr -d '\000' < "$SPEC" 2>/dev/null)
tier=$(printf '%s\n' "$TEXT" | sed -n 's/^Risk tier:[[:space:]]*//p' | head -n 1)
status=$(printf '%s\n' "$TEXT" | sed -n 's/^Status:[[:space:]]*//p' | head -n 1)
# section <heading>: lines under "## <heading>" up to the next "## ".
section() { printf '%s\n' "$TEXT" | awk -v h="## $1" '$0 ~ "^## " { on = ($0 == h) ; next } on'; }
rework=$(section "Risks / open questions" | grep -cE '^[-* ]*Rework [0-9]+:')
review=$(printf '%s\n' "$TEXT" | grep -E '^Review:' | tail -n 1)
verify=$(section "Verification log" | sed -n 's/^Result:[[:space:]]*//p' | tail -n 1 | tr -d '*`' | tr 'A-Z' 'a-z')
case "$verify" in *\|*) verify="" ;; pass*) verify=pass ;; fail*) verify=fail ;; *) verify="" ;; esac
common=$(git -C "$FAC_ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
repo=$(basename "$(dirname "${common:-$FAC_ROOT/.git}")")

LINE=$(jq -cn --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg repo "$repo" --arg key "$KEY" \
  --arg tier "$tier" --arg status "$status" --argjson rework "${rework:-0}" \
  --arg review "$review" --arg verify "$verify" --arg sid "$SID" \
  '{ts:$ts,repo:$repo,key:$key,tier:$tier,spec_status:$status,rework_loops:$rework,review_line:$review,verify_result:$verify,session_id:$sid}') \
  || { echo "factory log-run: could not build record" >&2; exit 0; }

printf '%s\n' "$LINE" >> "$OUT" 2>/dev/null || echo "factory log-run: cannot write $OUT" >&2
exit 0
