#!/usr/bin/env bash
# Release a desktop agent through GitHub Actions. CI builds, publishes and verifies it.
# Usage: ./bin/publish-agent.sh ubuntu|macos [patch|minor|major] [-m DESCRIPTION]
#   ubuntu|macos   Bump versions/<platform>-agent.txt, commit "agent-<platform>: DESCRIPTION VERSION"
#                  and push; that commit message is what starts the CI agent release.
#   -m TEXT        Commit description (default: "release").
#   -h, --help     Show this help.
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
platform="${1:-}"; shift || true
kind=patch desc=release
while [[ $# -gt 0 ]]; do
  case "$1" in
    patch|minor|major) kind="$1"; shift ;;
    -m) desc="${2:-}"; [[ -n "$desc" ]] || die '-m needs a description.'; shift 2 ;;
    *) die "Unknown option: $1" ;;
  esac
done
require_main
cd "$TT_ROOT"
case "$platform" in
  ubuntu|macos)
    file="versions/$platform-agent.txt"
    git diff --cached --quiet || die 'Commit or unstage staged changes first.'
    git fetch -q origin main
    [[ "$(git rev-list --count HEAD..origin/main)" -eq 0 ]] || die 'Local main is behind GitHub: run ./bin/pull-latest.sh.'
    old="$(tr -d '[:space:]' < "$file")"
    new="$(bump_file "$file" "$kind")"
    git commit -q -m "agent-$platform: $desc $new" -- "$file"
    git push -q origin main
    ok "$platform agent $old → $new pushed; GitHub Actions is building and publishing it."
    echo "   Follow it: gh run watch \$(gh run list -L1 --json databaseId --jq '.[0].databaseId')"
    ;;
  *) usage; exit 2 ;;
esac
