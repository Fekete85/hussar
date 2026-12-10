# Hussar – code guide

Native macOS chess trainer (Swift 6, SwiftUI, macOS 27). Scope, decisions and Definition of Done:
`docs/GOAL.md` (read it first). Design: `docs/design/design-doc.md`; ADRs in `docs/adr/`.
Operations and context (where it runs, release, owner decisions) are in the vault note
`20_Projects/sakk/sakk.md`, not here.

## Commands
- Models (once, git-ignored): `scripts/fetch-models.sh` → `Models/stockfish`, `Models/Maia3.mlmodelc`
  (bundled by project.yml into Contents/MacOS and Resources; package tests find them in `Models/`)
- Project: `xcodegen generate` (project.yml → Hussar.xcodeproj, not committed)
- Build: `xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd build`
- Tests: `scripts/test.sh` (all, prints `RESULT:`) · `scripts/test.sh --unit` · package only:
  `cd Packages/HussarKit && swift test`
- Strings: edit `l10n/strings.tsv` → `python3 scripts/tools/l10n.py build` (check runs in test.sh)
- Screenshots: `scripts/shot.sh <name> <en|hu> [-- -demoPGN <file>]`

## Layout
- `Hussar/` – app target: `HussarApp` + `AppDelegate` (AppKit main window hosting `RootView`;
  a SwiftUI WindowGroup did not open reliably when launched in the background), icon.
- `Packages/HussarKit/` – all code, one target per module (ADR-0005):
  - `ChessCore` – `GameState` (chesskit-swift wrapper: UCI/SAN entry, `PlayedMove` facts,
    outcomes incl. threefold), `SANLocalizer` (EN K Q R B N ↔ HU K V B F H), `PGN`,
    `ChessClock` (value type, time passed in), `GameRecord` (Codable game).
  - `Persistence` – SwiftData (`StoredGame` holds the `GameRecord` JSON, notes, coach messages),
    `GameStore` (main actor). `-uitest` = in-memory, `-uitestStore <dir>` = folder.
  - `BoardUI` – `BoardModel` (stable piece identities → animations; `sync` matches pieces,
    `apply` moves exactly the pieces of a move), `BoardView` (Canvas squares, pieces, drag,
    arrows, promotion picker, check glow, VoiceOver squares `square-e4`), piece SVGs.
  - `L10n` – the single String Catalog (generated) + `L10n.string(_:locale:)`.
  - `Engine` – `StockfishEngine` actor (UCI subprocess, lazy start, `shutdown()` when inactive;
    scores are Stockfish-normalised: 100 cp ≈ 50 % win chance).
  - `Maia` – `MaiaEngine` actor (Core ML; encoding mirrors upstream `maia3/dataset.py`: 8-ply
    history, black-to-move boards mirrored; policy 4096 + 256 promotions; sampling T=1, top-p 0.97).
  - `LocalUI` – `LocalGameController` (game, board, Maia opponent with a thinking pause, Learn
    hints via `Hint.make`, Practice clock, autosave, notes), `GameScreen`, `NewGameSheet`,
    `Engines` (service container, `-fastOpponent`), `PlayerRating` (adaptive Elo; UI tests use a
    separate defaults domain).
  - `AppUI` – `AppModel`, `RootView`, `SettingsView`.
  - `Coach`, `Training`, `Online`, `OnlineUI` – later milestones.
- `HussarUITests/` – XCUITest (real mouse events; use `click(forDuration:thenDragTo:)` for drags).
- `spike/` – M0 evidence (Python/Swift); third-party sources and models there are git-ignored.

## Conventions
- English identifiers, comments, commits. UI text: `Text("English key", bundle: .l10n)`; every
  key needs a row in `l10n/strings.tsv` (checked).
- Never create a chesskit `Board` outside `GameState` (its lazy global tables are made
  thread-safe there).
- Online modules must not import Engine, Maia or Coach (`scripts/check-fairplay.sh`).
- Tests: Swift Testing in the package; XCUITest for flows. No real-time sleeps when a condition
  can be awaited.
