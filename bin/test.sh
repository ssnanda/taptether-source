#!/usr/bin/env bash
# Run script syntax checks, Go agent tests and Flutter analysis/tests when available.
# Usage: ./bin/test.sh [--help]
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
[[ $# -eq 0 ]] || die "Unknown option: $1"
cd "$TT_ROOT"
say 'Bash script syntax'
while IFS= read -r script; do
  bash -n "$script" || die "Bash syntax check failed: $script"
done < <(printf '%s\n' release.sh; find bin ci desktop -name '*.sh' | sort)
say 'Go agent'
(cd agent && go test ./... && go vet ./...)
if command -v flutter >/dev/null 2>&1; then
  say 'Flutter app'
  (cd app && flutter pub get && flutter analyze && flutter test)
else
  warn 'Flutter not installed; Flutter checks skipped.'
fi
