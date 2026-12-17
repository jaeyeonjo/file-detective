#!/usr/bin/env bash
# Build the installer DMG: app on the left, Applications on the right, drawn
# over Design/dmg/dmg-background.svg. The Finder layout (.DS_Store) is written
# by dmgbuild, so no Finder automation permission is needed.
#
# Usage: scripts/make-dmg.sh [path/to/FileDetective.app] [output.dmg]
# Needs: rsvg-convert (brew install librsvg), python3, tiffutil.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/Build/Products/Release/FileDetective.app}"
OUT="${2:-$ROOT/build/File-Detective-macOS.dmg}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

[ -d "$APP" ] || { echo "app not found: $APP" >&2; exit 1; }
command -v rsvg-convert >/dev/null || { echo "rsvg-convert missing (brew install librsvg)" >&2; exit 1; }

# 1. Background: inject the fox icon as a PNG data URI, render @1x and @2x,
#    and combine them into one HiDPI TIFF.
rsvg-convert -w 112 -h 112 "$ROOT/Design/icon/fox-detective.svg" -o "$WORK/fox.png"
FOX_URI="data:image/png;base64,$(base64 < "$WORK/fox.png" | tr -d '\n')"
sed "s|FOX_ICON_DATA_URI|$FOX_URI|" "$ROOT/Design/dmg/dmg-background.svg" > "$WORK/bg.svg"
rsvg-convert -w 660 -h 400 "$WORK/bg.svg" -o "$WORK/bg.png"
rsvg-convert -w 1320 -h 800 "$WORK/bg.svg" -o "$WORK/bg@2x.png"
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/background.tiff" >/dev/null 2>&1

# 2. dmgbuild in a private virtualenv.
python3 -m venv "$WORK/venv"
"$WORK/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild

cat > "$WORK/settings.py" <<EOF
import os.path
app = defines["app"]
name = "File Detective.app"
format = "UDZO"
files = [(app, name)]
symlinks = {"Applications": "/Applications"}
background = defines["background"]
window_rect = ((200, 120), (660, 400))
icon_size = 128
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
icon_locations = {name: (180, 185), "Applications": (480, 185)}
EOF

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
"$WORK/venv/bin/dmgbuild" -s "$WORK/settings.py" \
  -D app="$APP" -D background="$WORK/background.tiff" \
  "File Detective" "$OUT"
hdiutil verify -quiet "$OUT"
echo "$OUT"
shasum -a 256 "$OUT"
