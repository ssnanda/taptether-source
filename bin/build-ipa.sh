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
  # Pending changes go up with a version bump first, so the IPA matches pushed source.
  "$TT_ROOT/bin/bump-version.sh" --if-dirty || die 'Version bump failed; nothing built or published.'
  # Fail now, not after a long build, if this version is already published.
  published="$(gh release view current -R "$TT_PUBLIC_REPO" --json name --jq '.name' 2>/dev/null | sed -E 's/^TapTether ([^ ]+).*/\1/')"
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
