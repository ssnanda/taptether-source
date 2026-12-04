#!/usr/bin/env bash
# Commit all pending changes with an app version bump, tag v<version> and push main.
# Every commit carries [skip ci]: bumping never starts GitHub Actions. Publishes nothing.
# Usage: ./bin/bump-version.sh [--if-dirty] [minor|patch|major|none]
#   (no kind)      Pick from a menu; Enter = Patch. The build number always goes up by one.
#   --if-dirty     Do nothing when there are no local changes.
#   -h, --help     Show this help.
set -Eeuo pipefail
source "$(dirname "$0")/lib/common.sh"
if_dirty=false kind=''
while [[ $# -gt 0 ]]; do
  case "$1" in
    --if-dirty) if_dirty=true; shift ;;
    minor|patch|major|none) kind="$1"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
require_main
cd "$TT_ROOT"
dirty=false
[[ -n "$(git status --porcelain --untracked-files=normal)" ]] && dirty=true
if [[ "$if_dirty" == true && "$dirty" != true ]]; then echo 'No local changes; skipping version bump.'; exit 0; fi
git fetch -q --tags origin main || die 'Cannot reach GitHub. Nothing was committed.'
git merge-base --is-ancestor origin/main HEAD || die 'Local main is behind or diverged from GitHub: run ./bin/pull-latest.sh first.'

old="$(tt_version)"
if [[ -z "$kind" ]]; then
  printf 'Version: %s\n  1. Patch (default)\n  2. Minor\n  3. Major\n  4. No bump (commit/push only)\nChoice [1]: ' "$old"
  read -r choice || choice=1
  case "${choice:-1}" in 2) kind=minor ;; 1) kind=patch ;; 3) kind=major ;; 4) kind=none ;; *) die 'Choose 1 to 4.' ;; esac
fi
[[ "$kind" != none || "$dirty" == true ]] || { echo 'No local changes and no bump: nothing to do.'; exit 0; }

new="$old"
if [[ "$kind" != none ]]; then
  new="$(bump_file VERSION "$kind")"
  if git rev-parse -q --verify "refs/tags/v$new" >/dev/null || git ls-remote --exit-code --tags origin "refs/tags/v$new" >/dev/null 2>&1; then
    printf '%s\n' "$old" > VERSION
    die "Tag v$new already exists."
  fi
  python3 - "$new" <<'PY'
import re, sys
from pathlib import Path
p = Path('app/pubspec.yaml')
s, n = re.subn(r'(?m)^version:\s*\S+\s*$', f'version: {sys.argv[1]}', p.read_text(), count=1)
if n != 1: raise SystemExit('Could not update app/pubspec.yaml version')
p.write_text(s)
PY
fi

git add -A
if git diff --cached --quiet; then echo 'Nothing staged; nothing to push.'; exit 0; fi
# Guard against accidentally committing credential files.
if git diff --cached --name-only | grep -E '(^|/)(\.env($|\.[^/]+$)|id_rsa|id_ed25519|credentials\.json|service-account\.json|.*\.p8$|.*\.p12$|.*\.pem$|.*\.mobileprovision$)' | grep -vE '\.env(\.[^/]+)?\.example$'; then
  git reset -q
  [[ "$kind" == none ]] || git checkout -q -- VERSION app/pubspec.yaml
  die 'Potentially sensitive file staged (listed above). Remove or ignore it, then retry.'
fi
if [[ "$kind" == none ]]; then
  git commit -q -m 'chore: update TapTether [skip ci]'
  git push -q origin main
else
  git commit -q -m "chore(release): v$new [skip ci]"
  git tag "v$new"
  git push -q --atomic origin main "refs/tags/v$new"
fi
ok "Pushed main $(git rev-parse --short HEAD) | version $old → $new"
