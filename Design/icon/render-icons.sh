#!/usr/bin/env bash
# Renders Design/icon/*.svg into App/Resources/Assets.xcassets.
#   AppIcon.appiconset    : 16..1024 PNGs + macOS Contents.json
#   MenuBarIcon.imageset  : 18pt PNG @1x/@2x, template rendering
#   MenuBarIconAlert.imageset : same + alert dot (template; app paints the dot red, see README.md)
# Requires: rsvg-convert (brew install librsvg)
# Optional: MENUBAR_VARIANT=nomag ./render-icons.sh  -> uses the no-magnifier silhouettes
set -euo pipefail

command -v rsvg-convert >/dev/null 2>&1 || { echo "rsvg-convert not found (brew install librsvg)" >&2; exit 1; }

ICON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$ICON_DIR/../.." && pwd)"
XCASSETS="$REPO_ROOT/App/Resources/Assets.xcassets"
APPICON="$XCASSETS/AppIcon.appiconset"
MB="$XCASSETS/MenuBarIcon.imageset"
MBA="$XCASSETS/MenuBarIconAlert.imageset"

case "${MENUBAR_VARIANT:-default}" in
  default) MB_SVG="$ICON_DIR/menubar.svg";       MBA_SVG="$ICON_DIR/menubar-alert.svg" ;;
  nomag)   MB_SVG="$ICON_DIR/menubar-nomag.svg"; MBA_SVG="$ICON_DIR/menubar-nomag-alert.svg" ;;
  *) echo "unknown MENUBAR_VARIANT: $MENUBAR_VARIANT (default|nomag)" >&2; exit 1 ;;
esac

mkdir -p "$APPICON" "$MB" "$MBA"
rm -f "$APPICON"/*.png "$MB"/*.png "$MB"/*.pdf "$MBA"/*.png "$MBA"/*.pdf

cat > "$XCASSETS/Contents.json" <<'JSON'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

# --- App icon -------------------------------------------------------------
for px in 16 32 64 128 256 512 1024; do
  rsvg-convert -w "$px" -h "$px" "$ICON_DIR/fox-detective.svg" -o "$APPICON/icon_${px}.png"
done

cat > "$APPICON/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "icon_16.png",   "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_32.png",   "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32.png",   "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_64.png",   "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128.png",  "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_256.png",  "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256.png",  "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_512.png",  "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512.png",  "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_1024.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

# --- Menu bar (PNG 18pt @1x/@2x) -----------------------------------------
# Not PDF: the silhouettes use an SVG luminance mask for knockouts, and Quartz
# renders rsvg/cairo's soft-mask PDF output as blank. PNG keeps it exact.
for pair in "$MB_SVG:$MB/menubar" "$MBA_SVG:$MBA/menubar-alert"; do
  src="${pair%%:*}"; out="${pair#*:}"
  rsvg-convert -w 18 -h 18 "$src" -o "${out}.png"
  rsvg-convert -w 36 -h 36 "$src" -o "${out}@2x.png"
done

write_imageset_json() { # $1 dir, $2 basename
  cat > "$1/Contents.json" <<JSON
{
  "images" : [
    { "filename" : "$2.png",    "idiom" : "universal", "scale" : "1x" },
    { "filename" : "$2@2x.png", "idiom" : "universal", "scale" : "2x" },
    { "idiom" : "universal", "scale" : "3x" }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "template-rendering-intent" : "template"
  }
}
JSON
}
write_imageset_json "$MB"  "menubar"
write_imageset_json "$MBA" "menubar-alert"

for f in "$XCASSETS/Contents.json" "$APPICON/Contents.json" "$MB/Contents.json" "$MBA/Contents.json"; do
  python3 -m json.tool "$f" >/dev/null
done

echo "Rendered icons into $XCASSETS (menu bar variant: ${MENUBAR_VARIANT:-default})"
