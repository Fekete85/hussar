#!/bin/bash
# Fair-play guard (docs/adr/ADR-0005): the online modules must not reach the engine, Maia or the
# coach, neither through the package graph nor through an import statement.
set -euo pipefail
cd "$(dirname "$0")/../Packages/HussarKit"
swift package describe --type json 2>/dev/null | python3 -c '
import json, sys
pkg = json.load(sys.stdin)
deps = {t["name"]: set(t.get("target_dependencies", [])) for t in pkg["targets"]}
forbidden = {"Engine", "Maia", "Coach"}
def closure(t, seen=None):
    seen = set() if seen is None else seen
    for d in deps.get(t, ()):
        if d not in seen:
            seen.add(d); closure(d, seen)
    return seen
bad = False
for t in ("Online", "OnlineUI"):
    reach = closure(t)
    hit = sorted(reach & forbidden)
    print(f"{t}: depends on {sorted(reach)}" + (f"  FORBIDDEN: {hit}" if hit else "  ok"))
    bad |= bool(hit)
sys.exit(1 if bad else 0)
'
if grep -rnE "^\s*(@testable\s+|@preconcurrency\s+)?import\s+(Engine|Maia|Coach)\b" Sources/Online Sources/OnlineUI; then
    echo "FORBIDDEN import in an online module"; exit 1
fi
echo "fair-play module boundaries: PASS"
