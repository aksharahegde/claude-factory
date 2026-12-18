#!/bin/sh
# Installs a git pre-commit hook that runs scripts/secret-scan.sh --staged, so the scan applies no
# matter how git commit is invoked. Never overwrites a hook it does not manage.
# Usage: sh scripts/install-hooks.sh [repo dir]

MARK='# factory-secret-scan'
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=${1:-$PWD}

COMMON=$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || { echo "install-hooks: not a git repo" >&2; exit 1; }
HOOKS=$(git -C "$REPO" config --get core.hooksPath 2>/dev/null) || HOOKS=""
case "$HOOKS" in "") HOOKS="$COMMON/hooks" ;; /*) ;; *) HOOKS="$REPO/$HOOKS" ;; esac
HOOK="$HOOKS/pre-commit"

if [ -f "$HOOK" ] && ! grep -qF "$MARK" "$HOOK"; then
  echo "install-hooks: $HOOK exists and is not managed by factory." >&2
  echo "Add this line to it: sh \"$HERE/secret-scan.sh\" --staged || exit 1" >&2
  exit 1
fi

mkdir -p "$HOOKS" || exit 1
cat > "$HOOK" <<HOOK_EOF
#!/bin/sh
$MARK
S="$HERE/secret-scan.sh"
[ -f "\$S" ] || exit 0
exec sh "\$S" --staged
HOOK_EOF
chmod +x "$HOOK"
echo "install-hooks: installed $HOOK"
