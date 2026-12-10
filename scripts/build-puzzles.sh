#!/bin/bash
# Builds the bundled puzzle database (Lichess puzzles, CC0) into Models/puzzles.sqlite:
# rating ≤ 2000, popularity ≥ 80, at least 500 plays, all themes (owner's choice, Stop 1).
# Also adds the Lichess chess-openings names (CC0). Re-run to refresh.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=build/puzzles; mkdir -p "$WORK" Models
[ -f "$WORK/puzzles.csv.zst" ] || curl -sSL -o "$WORK/puzzles.csv.zst" https://database.lichess.org/lichess_db_puzzle.csv.zst
if [ ! -d "$WORK/chess-openings" ]; then
    git clone -q --depth 1 https://github.com/lichess-org/chess-openings.git "$WORK/chess-openings"
fi
rm -f Models/puzzles.sqlite
zstd -dc "$WORK/puzzles.csv.zst" | python3 scripts/tools/puzzles_db.py Models/puzzles.sqlite "$WORK/chess-openings"
ls -la Models/puzzles.sqlite
