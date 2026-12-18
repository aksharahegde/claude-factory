#!/bin/sh
# Scans the added lines of a git diff for secret-looking content. Exit 1 on a hit or on any error.
# Usage: sh scripts/secret-scan.sh --staged | --head
#   --staged  index vs HEAD (what a plain git commit records)
#   --head    working tree vs HEAD (what git commit -a would record)
# Uses gitleaks as well when it is installed. Called by guard.sh and by the pre-commit hook.

PATTERNS='AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,}|xox[abpr]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sk_live_[0-9a-zA-Z]{20,}|eyJ[A-Za-z0-9_-]{10,}[.]eyJ[A-Za-z0-9_-]{10,}[.][A-Za-z0-9_-]{10,}'

case "${1:---staged}" in
  --staged) REF=--cached ;;
  --head) REF=HEAD ;;
  *) echo "usage: secret-scan.sh --staged | --head" >&2; exit 1 ;;
esac
git rev-parse -q --verify HEAD >/dev/null 2>&1 || REF=--cached

DIFF=$(GIT_CONFIG_NOSYSTEM=1 git -c core.attributesFile=/dev/null diff $REF -U0 --no-color --no-ext-diff --no-textconv --text) || { echo "secret scan: cannot read the diff" >&2; exit 1; }

if printf '%s\n' "$DIFF" | grep -E '^\+' | grep -Eq -- "$PATTERNS"; then
  echo "secret scan: the diff contains something that looks like a secret" >&2
  exit 1
fi

if [ "${1:---staged}" = --staged ] && command -v gitleaks >/dev/null 2>&1; then
  gitleaks protect --staged --no-banner --redact >/dev/null 2>&1 || {
    echo "secret scan: gitleaks reported findings or failed" >&2
    exit 1
  }
fi
exit 0
