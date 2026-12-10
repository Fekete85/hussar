#!/bin/bash
# Builds the app icon set from the chosen Higgsfield icon (see ASSETS.md).
# Adapted from MacCommander's make-icons.sh (copied, not shared).
#   scripts/make-icons.sh [icon-source.png]
set -euo pipefail
cd "$(dirname "$0")/.."
ICON_SRC=${1:-Assets/Source/candidates/icon-b.png}
SET=Hussar/Assets.xcassets/AppIcon.appiconset
TMP=build/icons
mkdir -p "$TMP" "$SET"
swiftc -O scripts/tools/squircle-icon.swift -o "$TMP/squircle-icon" 2>/dev/null
"$TMP/squircle-icon" "$ICON_SRC" Assets/Source/AppIcon-1024.png

rm -f "$SET"/*.png
json='{ "images" : ['
first=1
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$((size * scale)); suffix=""; [ "$scale" = 2 ] && suffix="@2x"
    name="icon_${size}x${size}${suffix}.png"
    sips -z $px $px Assets/Source/AppIcon-1024.png --out "$SET/$name" >/dev/null
    [ $first = 1 ] || json+=','
    first=0
    json+="{ \"filename\" : \"$name\", \"idiom\" : \"mac\", \"scale\" : \"${scale}x\", \"size\" : \"${size}x${size}\" }"
  done
done
json+='], "info" : { "author" : "xcode", "version" : 1 } }'
echo "$json" > "$SET/Contents.json"

ICONSET=$TMP/AppIcon.iconset
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
cp "$SET"/icon_*.png "$ICONSET/"
iconutil -c icns "$ICONSET" -o Assets/Source/AppIcon.icns
echo "App icon updated."
