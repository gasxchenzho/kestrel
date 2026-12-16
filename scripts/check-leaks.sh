#!/bin/bash
# Fails if a tracked file holds something that must not be public: a key, a private key,
# or a full private network address. Usage: scripts/check-leaks.sh [files...]
# With no arguments it checks every file git tracks. It prints file and line only, never the match.
set -uo pipefail
cd "$(dirname "$0")/.."
PATTERNS=(
  'sk-ant-[A-Za-z0-9_-]{10,}'                         # Anthropic keys and setup tokens
  'sk-(proj-)?[A-Za-z0-9_-]{32,}'                     # OpenAI-style keys
  'AIza[0-9A-Za-z_-]{35}'                             # Google API keys
  'gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}'
  'xox[abpr]-[A-Za-z0-9-]{10,}'                       # Slack tokens
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  '(^|[^0-9.])10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|$)'
  '(^|[^0-9.])192\.168\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|$)'
  '(^|[^0-9.])172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|$)'
)
# Names that are private to you (a company, an internal host) go one per line in
# .git/info/leak-patterns: that file is never committed, so the names stay off GitHub.
if [ -f .git/info/leak-patterns ]; then
  while IFS= read -r line; do [ -n "$line" ] && PATTERNS+=("$line"); done < .git/info/leak-patterns
fi
if [ $# -gt 0 ]; then FILES=("$@"); else
  FILES=(); while IFS= read -r f; do [ "$f" != scripts/check-leaks.sh ] && FILES+=("$f"); done < <(git ls-files)
fi
found=0
for p in "${PATTERNS[@]}"; do
  hits="$(grep -HnIiE -e "$p" -- "${FILES[@]}" 2>/dev/null | cut -d: -f1,2)"
  if [ -n "$hits" ]; then echo "$hits" | sed 's/^/  /'; found=1; fi
done
echo "checked ${#FILES[@]} files against ${#PATTERNS[@]} patterns"
if [ $found -ne 0 ]; then echo "FAILED: the lines above look like a key or a private address"; exit 1; fi
