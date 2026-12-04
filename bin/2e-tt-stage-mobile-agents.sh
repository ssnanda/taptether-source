#!/usr/bin/env bash
# Build native agents first, then stage checksummed installation archives as Flutter assets.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${TAPTETHER_USE_EXISTING_AGENT_RELEASE:-0}" == 1 ]]; then
  # App-only release: use previously published packages without building or
  # rewriting their version. Verified by bin/6-tt-fetch-existing-agents.sh.
  test -n "${TAPTETHER_AGENT_PACKAGE_VERSION:-}" || exit 1
elif [[ "${TAPTETHER_USE_PREBUILT_AGENTS:-0}" == 1 ]]; then
  python3 "$ROOT/tools/4-validate-desktop-installers.py" --platform all
else
  "$ROOT/bin/2b-tt-ubuntu.sh"
  if [[ "$(uname -s)" == Darwin ]]; then
    "$ROOT/bin/2b-tt-macos.sh"
  else
    echo 'macOS native builds require Mac/Xcode. Staging existing same-version Mac archives if present.'
  fi
fi
python3 - "$ROOT" <<'TT_STAGE_PY'
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tarfile

root = Path(sys.argv[1])
version = (root / "VERSION").read_text().strip()
agent_version = __import__("os").environ.get("TAPTETHER_AGENT_PACKAGE_VERSION", version)
outdir = root / "app" / "assets" / "agents"
outdir.mkdir(parents=True, exist_ok=True)
for old in outdir.iterdir():
    if old.is_file() and old.name != ".gitkeep":
        old.unlink()

installers = []
for platform, suffix, folder, prefix in (
    ("ubuntu", ".deb", "ubuntu", "taptether-agent_"),
    ("macos", ".tar.gz", "macos", "TapTetherAgent-macos-"),
):
    for arch in ("amd64", "arm64"):
        if platform == "ubuntu":
            name = f"taptether-agent_{agent_version}_{arch}.deb"
        else:
            name = f"TapTetherAgent-macos-{arch}-{agent_version}.tar.gz"
        source = root / "dist" / folder / name
        if not source.is_file():
            if platform == "ubuntu":
                raise SystemExit(f"Required Ubuntu installer missing: {source}")
            print(f"macOS installer not available: {name}")
            continue
        if source.stat().st_size < 1024:
            raise SystemExit(f"Refusing empty/unrealistic installer: {source}")
        if platform == "ubuntu":
            if source.open("rb").read(8) != b"!<arch>\n":
                raise SystemExit(f"Invalid .deb archive: {source}")
        elif not tarfile.is_tarfile(source):
            raise SystemExit(f"Invalid macOS tar archive: {source}")
        destination = outdir / name
        shutil.copyfile(source, destination)
        installers.append({
            "platform": platform, "arch": arch,
            "filename": name, "asset": f"assets/agents/{name}",
            "sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
            "bytes": destination.stat().st_size,
        })
# Bundle stable Screen Core separately to preserve the legacy five-file agent
# manifest while allowing fully offline SSH installation from the phone.
screen_version = (root / "SCREEN_CORE_VERSION").read_text().strip()
for arch in ("amd64", "arm64"):
    filename = f"TapTetherScreenCore-macos-{arch}-{screen_version}.tar.gz"
    source = root / "dist" / "macos" / filename
    if not source.is_file() or not tarfile.is_tarfile(source):
        raise SystemExit(f"Missing stable Screen Core archive: {filename}")
    destination = outdir / filename
    shutil.copyfile(source, destination)
    installers.append({
        "platform": "macos-screen-core", "arch": arch,
        "filename": filename, "asset": f"assets/agents/{filename}",
        "sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
        "bytes": destination.stat().st_size,
    })
# Bundle the exact installation helpers with the matching agents so the phone
# can deploy to an SSH-authenticated Ubuntu desktop without another computer.
for name, source in (
    ("4-ubuntu-desktop-setup.sh", root / "bin" / "4-ubuntu-desktop-setup.sh"),
    ("7-tt-update-ubuntu.sh", root / "bin" / "7-tt-update-ubuntu.sh"),
    ("taptether_tray.py", root / "desktop" / "ubuntu" / "taptether_tray.py"),
    ("TapTether-icon.png", root / "dist" / "branding" / "TapTether-icon.png"),
):
    if not source.is_file() or source.stat().st_size < 100:
        raise SystemExit(f"Required phone SSH provisioning asset missing: {source}")
    shutil.copyfile(source, outdir / name)

manifest = {"version": agent_version, "appVersion": version, "installers": installers}
(outdir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print("Staged Flutter agent assets:")
for row in installers:
    print(f"  {row['platform']} {row['arch']}: {row['filename']} ({row['bytes']} bytes)")
TT_STAGE_PY
