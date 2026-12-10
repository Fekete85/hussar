#!/bin/bash
# Release build → Developer ID signature (hardened runtime) → notarization → staple → DMG (also
# notarized and stapled). Adapted from MacCommander's package.sh (copied, not shared).
#   scripts/package.sh [--version X.Y.Z] [--build N] [--notary-profile NAME]
# The notarytool credentials live in the login keychain (xcrun notarytool store-credentials);
# the profile name is not a secret. Output: build/release/Hussar.app, build/Hussar-X.Y.Z.dmg (+ .sha256)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(awk -F' = ' '/^MARKETING_VERSION/ {print $2}' Config/App.xcconfig)
BUILD=$(awk -F' = ' '/^CURRENT_PROJECT_VERSION/ {print $2}' Config/App.xcconfig)
NOTARY_PROFILE=${NOTARY_PROFILE:-maccommander-notary}
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION=${2:?}; shift ;;
        --build) BUILD=${2:?}; shift ;;
        --notary-profile) NOTARY_PROFILE=${2:?}; shift ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || { echo "bad version: $VERSION" >&2; exit 2; }

LINE=$(security find-identity -v -p codesigning | grep '"Developer ID Application: ' | head -n 1)
[ -n "$LINE" ] || { echo "No Developer ID Application certificate in the keychain." >&2; exit 1; }
IDENTITY=$(awk '{print $2}' <<< "$LINE")
TEAM_ID=$(sed -n 's/.*(\([A-Z0-9]\{10\}\))"$/\1/p' <<< "$LINE")

for f in Models/stockfish Models/Maia3.mlmodelc Models/puzzles.sqlite; do
    [ -e "$f" ] || { echo "missing $f – run scripts/fetch-models.sh and scripts/build-puzzles.sh" >&2; exit 1; }
done

mkdir -p build/release build/test-logs
command -v xcodegen >/dev/null && xcodegen generate >/dev/null
echo "== Release build $VERSION ($BUILD), universal"
xcodebuild -project Hussar.xcodeproj -scheme Hussar -configuration Release -derivedDataPath build/release-dd \
    ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" clean build > build/test-logs/release-build.log 2>&1 \
    || { tail -30 build/test-logs/release-build.log; exit 1; }
# warnings in our own code (not in fetched packages or generated files)
WARN=$(grep -E "warning:" build/test-logs/release-build.log | grep -E "/(Hussar|Packages/HussarKit/Sources)/" | sort -u || true)
ERRS=$(grep -cE "error:" build/test-logs/release-build.log || true)
echo "build: $ERRS errors, $(printf '%s' "$WARN" | grep -c . || true) warnings in project code"
[ -z "$WARN" ] || echo "$WARN"
rm -rf build/release/Hussar.app
cp -R build/release-dd/Build/Products/Release/Hussar.app build/release/
APP=build/release/Hussar.app
lipo -archs "$APP/Contents/MacOS/Hussar"; lipo -archs "$APP/Contents/MacOS/stockfish"

notarize() {  # <file>
    local out
    out=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --timeout "${NOTARY_TIMEOUT:-45m}" 2>&1) || true
    echo "$out" | sed 's/^/  notarytool: /' | grep -E "id:|status:|Processing" | head -5
    grep -q 'status: Accepted' <<< "$out" || { echo "Notarization of $1 failed:"; echo "$out"; exit 1; }
}

echo "== Signing (team $TEAM_ID)"
# nested code first: the Stockfish helper, then any frameworks/bundles with code, then the app
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/MacOS/stockfish"
find "$APP/Contents" -name "*.dylib" -o -name "*.framework" | while read -r f; do
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$f"
done
codesign --force --options runtime --timestamp --sign "$IDENTITY" --entitlements Config/Hussar.entitlements "$APP"
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | tail -2
echo "== Notarizing the app"
ditto -c -k --keepParent "$APP" build/notarize-app.zip
notarize build/notarize-app.zip
rm -f build/notarize-app.zip
xcrun stapler staple "$APP" | tail -1
spctl -a -vv -t exec "$APP" 2>&1

echo "== DMG"
DMG="build/Hussar-$VERSION.dmg"
STAGE=build/dmg-stage; rm -rf "$STAGE" "$DMG"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
cp LICENSE "$STAGE/LICENSE.txt"; cp THIRD_PARTY_NOTICES.md "$STAGE/"
hdiutil create -quiet -volname "Hussar $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG" | tail -1
spctl -a -vv -t open --context context:primary-signature "$DMG" 2>&1
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Created $DMG ($(du -h "$DMG" | cut -f1)), sha256 $(cut -d' ' -f1 "$DMG.sha256")"
