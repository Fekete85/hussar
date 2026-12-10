#!/bin/bash
# Runs the whole suite and prints one RESULT line with the counts.
#   scripts/test.sh            unit (Swift package) + checks + UI tests
#   scripts/test.sh --unit     unit tests and checks only (no UI tests: they move the mouse)
# Exit 0 = all passed.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/test-logs
fail=0
echo "== l10n"; python3 scripts/tools/l10n.py check || fail=1
echo "== fair play"; scripts/check-fairplay.sh || fail=1
echo "== unit (swift test)"
(cd Packages/HussarKit && swift test 2>&1) > build/test-logs/unit.log
unit_rc=$?
unit_count=$(grep -oE "Test run with [0-9]+ tests" build/test-logs/unit.log | awk '{s+=$4} END {print s+0}')
unit_failed=$(grep -cE "✘ Test [A-Za-z0-9_]+\(.*\) failed after" build/test-logs/unit.log)
echo "unit: $unit_count tests, $unit_failed failed (exit $unit_rc)"
[ $unit_rc -eq 0 ] || fail=1
ui_count=0; ui_failed=0
if [ "${1:-}" != "--unit" ]; then
    echo "== UI tests (XCUITest – takes over the mouse for a minute)"
    command -v xcodegen >/dev/null && xcodegen generate >/dev/null
    xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd test > build/test-logs/ui.log 2>&1
    ui_rc=$?
    ui_count=$(grep -cE "^Test Case .* (passed|failed) \(" build/test-logs/ui.log)
    ui_failed=$(grep -cE "^Test Case .* failed \(" build/test-logs/ui.log)
    echo "ui: $ui_count tests, $ui_failed failed (exit $ui_rc)"
    [ $ui_rc -eq 0 ] || fail=1
fi
total=$((unit_count + ui_count))
if [ $fail -eq 0 ]; then
    echo "RESULT: PASSED – $total tests ($unit_count unit, $ui_count UI), l10n and fair-play checks green"
else
    echo "RESULT: FAILED – see build/test-logs/"
fi
exit $fail
