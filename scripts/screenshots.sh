#!/bin/bash
# Window-only screenshots of the main screens (EN + HU) via XCUITest → build/shots/.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null && xcodegen generate >/dev/null
SRC="$HOME/Library/Containers/hu.fekete.hussar.uitests.xctrunner/Data/tmp/hussar-shots"
rm -rf "$SRC"
xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd test -only-testing:HussarUITests/ScreenshotTests \
    > build/test-logs/screenshots.log 2>&1 || { tail -20 build/test-logs/screenshots.log; exit 1; }
mkdir -p build/shots
cp "$SRC"/*.png build/shots/
ls build/shots/
