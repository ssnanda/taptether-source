#!/usr/bin/env bash
# TapTether release: works out what changed since each surface was last released, asks a few
# Enter-to-accept questions up front, then runs only the bin/ commands that are needed:
#
#   Ubuntu agent   ./bin/publish-agent.sh ubuntu   commit + push; GitHub Actions builds and publishes
#   macOS agent    ./bin/publish-agent.sh macos    (agents go first so CI runs while the IPA builds)
#   iPhone app     ./bin/bump-version.sh → ./bin/build-ipa.sh  (builds, uploads, updates altstore.json)
#
# Markers (no tags): the last commit that changed altstore.json (the sync after an iOS publish),
# versions/ubuntu-agent.txt or versions/macos-agent.txt. Changed = commits since the marker plus
# uncommitted files.
#
# Usage: ./release.sh [options]
#   --dry-run              Show what changed and what would run; change nothing
#   --ios, --no-ios        Force or skip the iPhone app
#   --ubuntu, --no-ubuntu  Force or skip the Ubuntu agent
#   --macos, --no-macos    Force or skip the macOS agent
#   --test-first           Install a signed build on the USB iPhone first, publish after you confirm
#   -h, --help             Show this help
set -Eeuo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/bin/lib/common.sh"
cd "$TT_ROOT"

DRY=false TEST_FIRST=false
# bash 3.2 (macOS /bin/bash): plain variables, not associative arrays.
FORCE_ios='' FORCE_ubuntu='' FORCE_macos='' SKIP_ios='' SKIP_ubuntu='' SKIP_macos=''
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=true ;;
    --test-first) TEST_FIRST=true ;;
    --ios|--ubuntu|--macos) printf -v "FORCE_${arg#--}" true ;;
    --no-ios|--no-ubuntu|--no-macos) printf -v "SKIP_${arg#--no-}" true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Unknown option: $arg" ;;
  esac
done

STARTED=$SECONDS
elapsed() { local s=$((SECONDS - STARTED)); printf '%dm %02ds' $((s / 60)) $((s % 60)); }
HEAD_BEFORE="$(git rev-parse --short HEAD)"
LOGS="$TT_ROOT/dist/logs"

# failed STEP LINE… → red box with what already happened (a pushed bump is not undone) and where to look.
failed() {
  local step="$1"; shift
  local lines=("Step:     $step" "Version:  $(tt_version)")
  [[ "$(git rev-parse --short HEAD)" != "$HEAD_BEFORE" ]] && lines+=("Pushed:   $HEAD_BEFORE → $(git rev-parse --short HEAD) (already on GitHub)")
  lines+=("$@" "Time:     $(elapsed)")
  box "$R" '✗ RELEASE FAILED' "${lines[@]}"
  exit 1
}

# surface_of PATH → ios | agent (both desktop agents) | ubuntu | macos | windows | none | other
surface_of() {
  case "$1" in
    app/test/*|*.md|docs/*|bin/*|ci/build/apk.sh|.github/*|release.sh|altstore.json|VERSION|versions/*|ci/checks/*|ci/publish/*|tv/*|.gitignore|*/.gitkeep|.gitkeep|bootstrap-taptether.sh) echo none ;;
    app/*|ci/native/*|ci/build/ipa.sh|ci/build/stage-mobile-agents.sh|ci/tools/*|assets/branding/*) echo ios ;;
    agent/*|ci/build/agent.sh) echo agent ;;
    desktop/ubuntu/*|ci/build/agent-ubuntu.sh|ci/build/deb.sh) echo ubuntu ;;
    desktop/macos/*|ci/build/agent-macos.sh) echo macos ;;
    desktop/windows/*|ci/build/agent-windows.sh) echo windows ;;
    *) echo other ;;
  esac
}
belongs() { # SURFACE TARGET → does a change on SURFACE need TARGET released?
  [[ "$1" == "$2" ]] || [[ "$1" == agent && ( "$2" == ubuntu || "$2" == macos ) ]]
}
marker_file() { case "$1" in ios) echo altstore.json ;; *) echo "versions/$1-agent.txt" ;; esac; }
label() { case "$1" in ios) echo 'iPhone app  ' ;; ubuntu) echo 'Ubuntu agent' ;; macos) echo 'macOS agent ' ;; esac; }

# changed_since COMMIT → paths changed in later commits plus uncommitted/untracked paths.
# Pure renames (R100: same content, new path) need no rebuild and are left out.
changed_since() {
  { git diff --name-status -M "$1" HEAD | awk -F'\t' '$1 != "R100" {print $NF}'
    git status --porcelain --untracked-files=all | sed -E 's/^.{3}//; s/^.* -> //'
  } | sed '/^$/d' | sort -u
}

say 'What changed'
git fetch -q origin main 2>/dev/null || warn 'Could not reach GitHub; using local history.'
NEED_ios='' NEED_ubuntu='' NEED_macos='' MARK_ios='' MARK_ubuntu='' MARK_macos=''
for target in macos ubuntu ios; do
  mark="$(git log -1 --format=%h -- "$(marker_file "$target")")"
  printf -v "MARK_$target" '%s' "$mark"
  if [[ -z "$mark" ]]; then printf -v "NEED_$target" true; echo "$(label "$target"): never released; releasing."; continue; fi
  files="$(changed_since "$mark" | while read -r f; do belongs "$(surface_of "$f")" "$target" && echo "$f"; done || true)"
  count="$(printf '%s' "$files" | grep -c . || true)"
  if [[ "$count" -gt 0 ]]; then
    printf -v "NEED_$target" true
    echo "$(label "$target"): $count changed file(s) since $mark"
    printf '%s\n' "$files" | head -12 | sed 's/^/    /'
    [[ "$count" -gt 12 ]] && echo "    … and $((count - 12)) more"
  else
    printf -v "NEED_$target" false
    echo "$(label "$target"): no changes since $mark"
  fi
done
ALL="$(changed_since "${MARK_ios:-HEAD}")"
WINDOWS="$(printf '%s\n' "$ALL" | while read -r f; do [[ -n "$f" && "$(surface_of "$f")" == windows ]] && echo "$f"; done || true)"
[[ -z "$WINDOWS" ]] || echo 'Windows agent files changed (Windows is released from CI only).'
OTHER="$(printf '%s\n' "$ALL" | while read -r f; do [[ -n "$f" && "$(surface_of "$f")" == other ]] && echo "$f"; done || true)"
[[ -z "$OTHER" ]] || { echo 'Changed files outside every surface (released by nothing here):'; printf '%s\n' "$OTHER" | head -8 | sed 's/^/    /'; }

# --no-* wins, then --<surface>, then what changed.
for target in macos ubuntu ios; do
  skip="SKIP_$target" force="FORCE_$target"
  if [[ -n "${!skip}" ]]; then printf -v "NEED_$target" false; elif [[ -n "${!force}" ]]; then printf -v "NEED_$target" true; fi
done
yn() { [[ "$1" == true ]] && echo YES || echo NO; }
if [[ "$DRY" == true ]]; then
  box "$Y" 'DRY RUN: nothing changed' "macOS agent:  $(yn "$NEED_macos")" "Ubuntu agent: $(yn "$NEED_ubuntu")" "iPhone app:   $(yn "$NEED_ios")"
  exit 0
fi

# Up-front questions; Enter accepts the detected answer. Nothing runs until all are answered.
say 'Release'
choose() { # LABEL DETECTED → true/false
  local reply hint; [[ "$2" == true ]] && hint='Y/n' || hint='y/N'
  printf '  %s? [%s] ' "$1" "$hint" >&2; read -r reply
  if [[ -z "$reply" ]]; then echo "$2"; elif [[ "$reply" =~ ^[Yy] ]]; then echo true; else echo false; fi
}
DO_macos="$(choose 'Publish macOS agent (CI)' "$NEED_macos")"
DO_ubuntu="$(choose 'Publish Ubuntu agent (CI)' "$NEED_ubuntu")"
DO_ios="$(choose "Publish iPhone app$( [[ "$TEST_FIRST" == true ]] && echo ' (USB install test first)')" "$NEED_ios")"
if [[ "$DO_macos" != true && "$DO_ubuntu" != true && "$DO_ios" != true ]]; then
  box "$G" '✓ NOTHING TO RELEASE' 'The iPhone app and desktop agents are up to date.'
  exit 0
fi
DESC=''
if [[ "$DO_macos" == true || "$DO_ubuntu" == true ]]; then
  printf '  Agent release description [release]: ' >&2; read -r DESC; DESC="${DESC:-release}"
fi

require_main
# Releases are built from pushed main: pending work goes up with a version bump, once.
BUMPED=false
if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  say 'Uncommitted changes (committed with a version bump)'
  git status --short | head -15
  ./bin/bump-version.sh || failed 'Version bump (bin/bump-version.sh)' 'Result:   nothing released'
  BUMPED=true
fi

mkdir -p "$LOGS"
SUMMARY=()
# Agents first: CI builds them while the IPA builds here.
for target in macos ubuntu; do
  var="DO_$target"
  if [[ "${!var}" == true ]]; then
    say "Publish $target agent (./bin/publish-agent.sh $target)"
    ./bin/publish-agent.sh "$target" -m "$DESC" || failed "Publish $target agent" "Result:   $target agent not released"
    SUMMARY+=("$(label "$target"): ✓ $(tr -d '[:space:]' < "versions/$target-agent.txt") pushed; CI is publishing")
  else
    SUMMARY+=("$(label "$target"): – skipped")
  fi
done

# run_logged LABEL LOG CMD… → run with output in LOG and one live status line.
run_logged() {
  local label="$1" log="$2" pid rc=0; shift 2
  "$@" </dev/null >"$log" 2>&1 & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r\033[K  %s  %s: %s' "$(elapsed)" "$label" "$(tail -n 1 "$log" 2>/dev/null | tr -d '\r' | cut -c1-60)"
    sleep 2
  done
  wait "$pid" || rc=$?
  printf '\r\033[K'
  return "$rc"
}

if [[ "$DO_ios" == true ]]; then
  if [[ "$BUMPED" != true ]]; then
    say 'Version bump (./bin/bump-version.sh)'
    ./bin/bump-version.sh minor || failed 'Version bump' 'Result:   iPhone app not built or published'
  fi
  VERSION_NOW="$(tt_version)"
  if [[ "$TEST_FIRST" == true ]]; then
    say 'Signed USB install for testing (./bin/install-iphone.sh)'
    ./bin/install-iphone.sh || failed 'USB install (bin/install-iphone.sh)' 'Result:   nothing published' "Log:      app/build/iphone-install-build.log"
    ask 'Installed build works, publish it?' || { box "$Y" 'STOPPED BEFORE PUBLISHING' "Version $VERSION_NOW is pushed but not published." 'Publish later: ./release.sh --ios'; exit 0; }
  fi
  say "Build and publish IPA $VERSION_NOW (./bin/build-ipa.sh)"
  run_logged 'IPA' "$LOGS/build-ipa.log" ./bin/build-ipa.sh || failed 'Build and publish IPA (bin/build-ipa.sh)' 'Result:   not published unless the log says uploaded' "Log:      $LOGS/build-ipa.log" "Error:    $(grep -m1 -E 'ERROR|error:|Error:|Failed' "$LOGS/build-ipa.log" | cut -c1-80)"
  ok "Published TapTether $VERSION_NOW: altstore.json updated"
  SUMMARY+=("iPhone app:   ✓ $VERSION_NOW published; refresh Sideloop/AltStore")
else
  SUMMARY+=("iPhone app:   – skipped")
fi

SUMMARY+=("Commit:       $(git rev-parse --short HEAD)  ($(git log -1 --format=%s | cut -c1-44))" "Logs:         dist/logs/" "Time:         $(elapsed)")
box "$G" '✓ RELEASE COMPLETE' "${SUMMARY[@]}"
[[ "$DO_macos" == true || "$DO_ubuntu" == true ]] && echo "Agent CI runs: gh run list -L 3   (watch: gh run watch)"
exit 0
