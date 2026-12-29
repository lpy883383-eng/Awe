#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

patterns='(api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret|password)[[:space:]]*[:=][[:space:]]*["\x27]?[A-Za-z0-9_./+=-]{16,}|bearer[[:space:]]+[A-Za-z0-9._~+/-]{16,}|(set-cookie|cookie)[[:space:]]*[:=][[:space:]]*["\x27]?[^[:space:]"=;]+=[^[:space:]"=;]{16,}|-----BEGIN[[:space:]][A-Z0-9[:space:]]*PRIVATE[[:space:]]KEY-----'

if rg -q -i --no-messages --hidden --glob '!.git/**' --glob '!build/**' "$patterns" .; then
  printf '%s\n' 'Sensitive credentials detected'
  exit 1
else
  result=$?
  if [ "$result" -ne 1 ]; then
    printf '%s\n' 'Credential scan failed'
    exit "$result"
  fi
fi

printf '%s\n' 'No sensitive credentials detected'
