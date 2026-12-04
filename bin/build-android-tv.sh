#!/usr/bin/env bash
# Experimental Android TV APK. It currently uses the mobile layout (not TV-optimized). Never publishes.
# Usage: ./bin/build-android-tv.sh [--help] [extra flutter build arguments]
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
exec "$TT_ROOT/bin/build-apk.sh" "$@"
