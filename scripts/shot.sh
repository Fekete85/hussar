#!/bin/bash
# Launches the Debug app in a language, optionally with a demo game, and captures its window.
#   scripts/shot.sh <name> <en|hu> [-- extra app args]
# Env: SHOT_DELAY (default 3 s), SHOT_APPEARANCE (light|dark, default light)
# Output: build/shots/<name>-<lang>-0.png
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=$1; LANG_CODE=$2; shift 2
[ "${1:-}" = "--" ] && shift
APP=build/dd/Build/Products/Debug/Hussar.app
[ -x build/winshot ] || swiftc -O scripts/tools/winshot.swift -o build/winshot 2>/dev/null
mkdir -p build/shots
if [ "${SHOT_APPEARANCE:-light}" = dark ]; then STYLE=(-AppleInterfaceStyle Dark); else STYLE=(); fi
"$APP/Contents/MacOS/Hussar" -uitest -AppleLanguages "($LANG_CODE)" -HussarLanguage "$LANG_CODE" \
    ${STYLE[@]+"${STYLE[@]}"} "$@" >/dev/null 2>&1 &
PID=$!
sleep "${SHOT_DELAY:-3}"
open -a "$PWD/$APP" 2>/dev/null || true   # inactive windows are captured greyed out
sleep 0.6
build/winshot $PID "build/shots/$NAME-$LANG_CODE" >/dev/null
kill $PID 2>/dev/null || true
wait $PID 2>/dev/null || true
echo "build/shots/$NAME-$LANG_CODE-0.png"
