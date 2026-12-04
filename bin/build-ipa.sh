#!/usr/bin/env bash
# Build the unsigned IPA, upload it to the public GitHub release and update altstore.json there
# (what Sideloop reads), then commit and push the synced altstore.json here.
# Usage: ./bin/build-ipa.sh [--local] [--help] [extra flutter build arguments]
#   --local        Build into dist/ios/ only; upload and change nothing on GitHub.
#   -h, --help     Show this help.
# Uses GH_TOKEN, otherwise your gh login.
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
help_if_asked "${1:-}"
publish=true
if [[ "${1:-}" == --local ]]; then publish=false; shift; fi
if [[ "$publish" == true ]]; then
  require_main
  need gh 'brew install gh; gh auth login'
  cd "$TT_ROOT"
  # A previous build rewrites altstore.json locally; that alone is not a change to release.
  git diff --quiet -- altstore.json || git checkout -q -- altstore.json
  published="$(gh release view current -R "$TT_PUBLIC_REPO" --json name --jq '.name' 2>/dev/null | sed -E 's/^TapTether ([^ ]+).*/\1/')"
  [[ -n "$published" ]] || die 'Cannot read the published version from GitHub.'
  # Pending changes go up first, so the IPA matches pushed source. Bump only when the
  # current VERSION is already published; a retry after a failed upload keeps its version.
  if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
    if [[ "$published" == "$(tt_version)" ]]; then
      "$TT_ROOT/bin/bump-version.sh" || die 'Version bump failed; nothing built or published.'
    else
      echo "$(tt_version) is not published yet: committing changes without another bump."
      "$TT_ROOT/bin/bump-version.sh" none || die 'Commit failed; nothing built or published.'
    fi
  fi
  # Fail now, not after a long build, if this version is already published.
  if [[ "$published" == "$(tt_version)" ]]; then
    die "$(tt_version) is already published. Make a change (or run ./bin/bump-version.sh) first."
  fi
fi
bash "$TT_ROOT/ci/build/ipa.sh" --no-publish "$@"
version="$(tt_version)"
if [[ "$publish" != true ]]; then
  ok "Built dist/ios/TapTether-$version-unsigned.ipa (not uploaded)."
  exit 0
fi
bash "$TT_ROOT/ci/publish/mobile-only.sh"
cd "$TT_ROOT"
if git diff --quiet -- altstore.json; then
  echo 'altstore.json already in sync.'
else
  git commit -q -m "chore: sync AltStore $version [skip ci]" -- altstore.json
  git push -q origin main
fi
ok "TapTether $version uploaded and altstore.json updated: refresh Sideloop on the iPhone."
