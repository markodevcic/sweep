#!/bin/zsh
# Renders the app icon with scripts/IconRenderer.swift and packs it into build/AppIcon.icns.
set -euo pipefail
ROOT="${0:A:h:h}"
SET="$ROOT/build/AppIcon.iconset"
rm -rf "$SET" && mkdir -p "$SET"
swift "$ROOT/scripts/IconRenderer.swift" "$SET/icon_512x512@2x.png" 1024
for s in 16 32 128 256 512; do
  sips -z $s $s "$SET/icon_512x512@2x.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$SET/icon_512x512@2x.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ROOT/build/AppIcon.icns"
rm -rf "$SET"
echo "Icon written to build/AppIcon.icns"
