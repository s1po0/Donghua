#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# OPTIONAL. The game runs without this script using its built-in terrain
# (scripts/fallback_terrain.gd). Use this only if you want the Terrain3D
# backend, which is much faster on big worlds.
# ─────────────────────────────────────────────────────────────────────────────
#
# Download the Terrain3D native binaries (libterrain.*) into
# addons/terrain_3d/bin/ for this platform.
#
# The repository vendors the Terrain3D *addon* (GDScript + shaders), but not
# the compiled GDExtension libraries: they are ~13 MB per platform and are
# platform/architecture specific. Run this once, or copy the bin/ folder from
# the release zip by hand.
#
#   ./tools/install_terrain_bin.sh            # linux.x86_64
#   ./tools/install_terrain_bin.sh 1.1.0-stable
set -euo pipefail

VERSION="${1:-1.1.0-stable}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_DIR="$ROOT/addons/terrain_3d/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [ -d "$BIN_DIR" ] && ls "$BIN_DIR"/libterrain.* >/dev/null 2>&1; then
  echo "Terrain3D binaries already present in addons/terrain_3d/bin/"
  exit 0
fi

URL="https://github.com/TokisanGames/Terrain3D/releases/download/v${VERSION}/Terrain3D_v${VERSION}.zip"
echo "Downloading $URL"
curl -fL --retry 3 -o "$TMP/terrain3d.zip" "$URL"

mkdir -p "$BIN_DIR"
unzip -q "$TMP/terrain3d.zip" -d "$TMP/out"
# The release zip contains addons/terrain_3d/bin/ plus docs and demo data.
if [ -d "$TMP/out/addons/terrain_3d/bin" ]; then
  cp -R "$TMP/out/addons/terrain_3d/bin/." "$BIN_DIR/"
else
  echo "Unexpected zip layout; please copy addons/terrain_3d/bin manually." >&2
  exit 1
fi

echo "Installed:"
ls -1 "$BIN_DIR" | sed 's/^/  /'
echo
echo "Re-open the project in Godot 4.5+ and run scenes/main.tscn (F5)."
