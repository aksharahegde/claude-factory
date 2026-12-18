#!/bin/sh
# Records the sha256 of .claude/factory.json for a repo in $CLAUDE_PLUGIN_DATA/trusted.json.
# Run by the user (/factory:trust, ! prefix), never by the agent: the guard refuses to run it.
# Usage: sh scripts/trust.sh [repo dir]

. "$(dirname "$0")/lib.sh"

command -v jq >/dev/null 2>&1 || { echo "factory trust: jq is not installed" >&2; exit 1; }
[ -n "${CLAUDE_PLUGIN_DATA:-}" ] || { echo "factory trust: CLAUDE_PLUGIN_DATA is not set" >&2; exit 1; }

FAC_ROOT=$(fac_root "${1:-$PWD}") || { echo "factory trust: no .claude/factory.json found" >&2; exit 1; }
jq -e . "$FAC_ROOT/.claude/factory.json" >/dev/null 2>&1 || { echo "factory trust: factory.json is not valid JSON" >&2; exit 1; }

HASH=$(fac_hash "$FAC_ROOT/.claude/factory.json")
[ -n "$HASH" ] || { echo "factory trust: no sha256 tool (shasum or sha256sum)" >&2; exit 1; }
KEY=$(fac_repo_key "$FAC_ROOT")

umask 077
mkdir -p "$CLAUDE_PLUGIN_DATA" || exit 1
STORE="$CLAUDE_PLUGIN_DATA/trusted.json"
if ! { [ -f "$STORE" ] && jq -e . "$STORE" >/dev/null 2>&1; }; then echo '{}' > "$STORE"; fi
TMP="$STORE.tmp.$$"
jq --arg k "$KEY" --arg h "$HASH" '. + {($k): $h}' "$STORE" > "$TMP" && mv "$TMP" "$STORE" || { rm -f "$TMP"; exit 1; }
echo "factory trust: recorded $HASH for $KEY"
