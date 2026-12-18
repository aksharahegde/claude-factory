#!/bin/sh
# Exercises secret-scan.sh and install-hooks.sh in throwaway repos. Run: sh scripts/test/secret_scan_test.sh
here=$(cd "$(dirname "$0")" && pwd)
SCAN="$here/../secret-scan.sh"
INSTALL="$here/../install-hooks.sh"
fail=0
total=0

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

expect() { # expect <name> <expected rc> <actual rc>
  total=$((total + 1))
  if [ "$2" -ne "$3" ]; then
    echo "FAIL: $1 (expected $2, got $3)"
    fail=$((fail + 1))
  fi
}

mkrepo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config user.email t@t
  git -C "$1" config user.name t
}

R="$TMP/repo"
mkrepo "$R"
echo hi > "$R/a.txt"
git -C "$R" add a.txt

(cd "$R" && sh "$SCAN" --staged >/dev/null 2>&1); expect "unborn repo, clean" 0 $?
git -C "$R" commit -qm init

printf 'k=%s%s\n' "AKIA" "ABCDEFGHIJKLMNOP" > "$R/s.txt"
git -C "$R" add s.txt
(cd "$R" && sh "$SCAN" --staged >/dev/null 2>&1); expect "staged AWS key" 1 $?
(cd "$R" && sh "$SCAN" --head >/dev/null 2>&1);   expect "head mode sees staged key" 1 $?
git -C "$R" reset -q s.txt
(cd "$R" && sh "$SCAN" --staged >/dev/null 2>&1); expect "untracked file not scanned" 0 $?
rm -f "$R/s.txt"

printf 'k=%s%s\n' "ghp_" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" >> "$R/a.txt"
(cd "$R" && sh "$SCAN" --staged >/dev/null 2>&1); expect "unstaged edit, staged mode" 0 $?
(cd "$R" && sh "$SCAN" --head >/dev/null 2>&1);   expect "unstaged edit, head mode" 1 $?
git -C "$R" checkout -q a.txt
(cd "$R" && sh "$SCAN" --bogus >/dev/null 2>&1);  expect "bad flag" 1 $?
(cd "$TMP" && sh "$SCAN" --staged >/dev/null 2>&1); expect "not a git repo fails closed" 1 $?

# Hook installation
sh "$INSTALL" "$R" >/dev/null 2>&1; expect "install hook" 0 $?
printf 'k=%s%s\n' "AKIA" "ABCDEFGHIJKLMNOP" > "$R/s.txt"
git -C "$R" add s.txt
git -C "$R" commit -qm bad >/dev/null 2>&1; expect "hook blocks secret commit" 1 $?
git -C "$R" reset -q s.txt && rm -f "$R/s.txt"
echo more >> "$R/a.txt"
git -C "$R" commit -qam ok >/dev/null 2>&1; expect "hook allows clean commit" 0 $?
sh "$INSTALL" "$R" >/dev/null 2>&1; expect "reinstall is idempotent" 0 $?

R2="$TMP/repo2"
mkrepo "$R2"
mkdir -p "$R2/.git/hooks"
printf '#!/bin/sh\nexit 0\n' > "$R2/.git/hooks/pre-commit"
sh "$INSTALL" "$R2" >/dev/null 2>&1; expect "foreign hook not overwritten" 1 $?
grep -q factory-secret-scan "$R2/.git/hooks/pre-commit"; expect "foreign hook untouched" 1 $?

R3="$TMP/repo3"
mkrepo "$R3"
git -C "$R3" config core.hooksPath .githooks
sh "$INSTALL" "$R3" >/dev/null 2>&1; expect "hooksPath install" 0 $?
[ -x "$R3/.githooks/pre-commit" ]; expect "hooksPath hook written" 0 $?

echo "$((total - fail))/$total passed"
[ "$fail" -eq 0 ]
