#!/usr/bin/env bash
# Build every desktop agent, then the APK and (on macOS) the IPA, locally. Never publishes.
# Usage: ./bin/build-all.sh [--help]
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
"$TT_ROOT/bin/build-agents.sh" all
if command -v flutter >/dev/null 2>&1; then
  "$TT_ROOT/bin/build-apk.sh"
  [[ "$(uname -s)" == Darwin ]] && "$TT_ROOT/bin/build-ipa.sh" --local
else
  warn 'Flutter missing: mobile builds skipped.'
fi
