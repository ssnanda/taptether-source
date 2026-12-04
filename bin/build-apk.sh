#!/usr/bin/env bash
# Build the Android APK locally. Never publishes.
# Usage: ./bin/build-apk.sh [--help] [extra flutter build arguments]
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
exec bash "$TT_ROOT/ci/build/apk.sh" --no-publish "$@"
