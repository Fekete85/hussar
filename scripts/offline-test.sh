#!/bin/bash
# D10 offline test: the app runs with every network request blocked except localhost (`-offline`,
# a URLProtocol guard) – play, hints, coach, puzzles, endgames and review must work, and Lichess
# must show its offline state. Also runs the unit tests, which need no network.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/test-logs
(cd Packages/HussarKit && swift test 2>&1) > build/test-logs/offline-unit.log; unit=$?
echo "unit tests (no network used): $(grep -oE "Test run with [0-9]+ tests" build/test-logs/offline-unit.log | awk '{s+=$4} END {print s}') tests, exit $unit"
xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd test -only-testing:HussarUITests/OfflineUITests \
    > build/test-logs/offline-ui.log 2>&1; ui=$?
grep -E "^D10 OFFLINE|Test Case .*(passed|failed)" build/test-logs/offline-ui.log
[ $unit -eq 0 ] && [ $ui -eq 0 ] && echo "OFFLINE TEST: PASSED" || { echo "OFFLINE TEST: FAILED"; exit 1; }
