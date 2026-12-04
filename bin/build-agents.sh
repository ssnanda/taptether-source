#!/usr/bin/env bash
# Build desktop agents locally into dist/: macOS .tar.gz and Ubuntu .deb. Never publishes.
# Usage: ./bin/build-agents.sh [all|macos|ubuntu]   (default: all)
# Publish agents through CI with ./bin/publish-agent.sh.
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
target="${1:-all}"
case "$target" in all) platforms=(macos ubuntu) ;; macos|ubuntu) platforms=("$target") ;; *) usage >&2; exit 2 ;; esac
for platform in "${platforms[@]}"; do
  say "Building $platform agent"
  bash "$TT_ROOT/ci/build/agent-$platform.sh"
done
ok "Built: ${platforms[*]}"
