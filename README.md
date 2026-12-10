# Huszár / Hussar

A calm native macOS app for learning and playing chess. It plays like a human at your level
(Maia-3), analyses your games (Stockfish 19) and explains your mistakes in English or Hungarian
with a local LLM (LM Studio). Everything runs offline, except online play on Lichess.
Licence: **AGPL-3.0** (see [LICENSE](LICENSE); Maia-3 weights are AGPL-3.0, Stockfish GPL-3.0).

**Status:** milestone 1 of 6 – app shell, animated 2D board (click and drag moves, legal-move
dots, promotion picker, flip, coordinates, check glow, Reduce Motion), English/Hungarian UI and
notation, autosave and resume. The opponent, coach, puzzles and Lichess follow
([work plan](docs/plans/work-plan.md), [scope](docs/GOAL.md)).

## Requirements
- macOS 27 on Apple silicon, Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build and run
```sh
xcodegen generate                       # writes Hussar.xcodeproj from project.yml
xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd build
open build/dd/Build/Products/Debug/Hussar.app
```

## Tests
```sh
scripts/test.sh          # l10n + fair-play checks, Swift package tests, XCUITest UI tests
scripts/test.sh --unit   # without the UI tests (they take over the mouse)
```
Prints one `RESULT:` line with the test counts.

## Other scripts
- `scripts/shot.sh <name> <en|hu> [-- app args]` – window screenshot into `build/shots/`
- `scripts/make-icons.sh` – app icon from the Higgsfield source (see [ASSETS.md](ASSETS.md))
- `scripts/tools/split_pieces.py` – splits the piece sheet SVG into 12 board-ready SVGs
- `scripts/tools/l10n.py build|check` – String Catalog from `l10n/strings.tsv` / missing keys
- `scripts/check-fairplay.sh` – online modules must not reach engine, Maia or coach

## Layout
See [CLAUDE.md](CLAUDE.md) for the code layout and conventions, `docs/` for the PRD, ADRs,
design doc, spike report and style guide.
