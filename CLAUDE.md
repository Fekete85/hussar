# Hussar – code guide

Native macOS chess trainer (Swift 6, SwiftUI, macOS 27). Scope, decisions and Definition of Done:
`docs/GOAL.md` (read it first). Design: `docs/design/design-doc.md`; ADRs in `docs/adr/`.
Operations and context (where it runs, release, owner decisions) are in the vault note
`20_Projects/sakk/sakk.md`, not here.

## Commands
- Models (once, git-ignored): `scripts/fetch-models.sh` → `Models/stockfish`, `Models/Maia3.mlmodelc`;
  `scripts/build-puzzles.sh` → `Models/puzzles.sqlite`
  (bundled by project.yml into Contents/MacOS and Resources; package tests find them in `Models/`)
- Project: `xcodegen generate` (project.yml → Hussar.xcodeproj, not committed)
- Build: `xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd build`
- Tests: `scripts/test.sh` (all, prints `RESULT:`) · `scripts/test.sh --unit` · package only:
  `cd Packages/HussarKit && swift test`
- Strings: edit `l10n/strings.tsv` → `python3 scripts/tools/l10n.py build` (check runs in test.sh)
- Screenshots: `scripts/screenshots.sh` (window only, EN + HU) · `scripts/shot.sh <name> <en|hu>`
- Release: `scripts/package.sh` (sign, notarize with the keychain profile, staple, DMG)
- Performance (D11): `PerformanceUITests` – the app plays a line itself (`-perfDemo`) while a display
  link records frame times (`-frameStats`); `-reduceMotion` forces the reduced path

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
    arrows with number badges, promotion picker, check glow, capture burst, VoiceOver squares `square-e4`),
    `BoardWithTrays` (1.1: captured-pieces trays above/below from `ChessCore.CapturedPieces`, capture
    flight into the tray; `tray-white`/`tray-black` labels, `balance-<colour>`), piece SVGs,
    `Art` (illustrations), `Sounds` (per-piece effects, played off the main thread – on it they cost
    12–20 ms a move), `FrameStats`/`Motion`.
  - `L10n` – the single String Catalog (generated) + `L10n.string(_:locale:)`.
  - `Engine` – `StockfishEngine` actor (UCI subprocess, lazy start, `shutdown()` when inactive;
    scores are Stockfish-normalised: 100 cp ≈ 50 % win chance).
  - `Maia` – `MaiaEngine` actor (Core ML; encoding mirrors upstream `maia3/dataset.py`: 8-ply
    history, black-to-move boards mirrored; policy 4096 + 256 promotions; sampling T=1, top-p 0.97).
  - `Coach` – `Geometry` + `MotifDetector` (hanging, fork, pin, skewer, discovered attack, mate
    threat, back rank, material; 42-position fixture), `Review` (WDL expected-score drop:
    0.10/0.20/0.30), `FactSet` / `PositionFacts` (all facts from code), `GroundingValidator`
    (squares, SAN, piece-on-square, ownership from the real boards, numbers, HU terms),
    `CoachService` (LM Studio, `reasoning_effort: none`, ttl, one retry, then `Templates` EN/HU),
    recap and chat answers. 1.1: `MovePurpose` (aims of a move, code only: captures, threats via
    null-move, stops, develops, centre, castling, open file, passed pawn, prepares), `Candidate`
    (MultiPV hint alternatives, cp win-chance drop < 0.05 / < 0.10), `PlanFacts`, `WhyFacts`
    (mine / theirs), `Ground`/`GroundBuilder` (grounding over several boards), `PurposeTemplates`,
    `ExplainPrompt`; recorded live answers with their facts in `Fixtures/recorded-explain.json`.
    Never imported by online modules.
  - `Training` – `PuzzleStore` (read-only SQLite, `Models/puzzles.sqlite`), `PuzzleSession`,
    `SpacedRepetition` (SM-2 variant, 20/day), `EndgameDrill` (positions checked with Stockfish),
    `OpeningBook`, `Calibration`.
  - `LocalUI` – `LocalGameController` (game, board, Maia opponent with a thinking pause, Learn
    hints via `Hint.make`, Practice clock, autosave, notes, coach chat, recap), `GameScreen`,
    `NewGameSheet`, `ReviewController`/`ReviewScreen`, `PuzzleController`/`PuzzlesScreen`,
    `EndgameScreen`, `Onboarding`, `Engines` (services, `-fastOpponent`, `-noLLM`),
    `PlayerRating` (adaptive Elo; UI tests use a separate defaults domain).
  - `AppUI` – `AppModel` (also imports finished Lichess games, "Where was I?": AI recap for local
    games, notes only for online games), `RootView`, `SettingsView`, `MenuBarContent`,
    `NetworkGuard` (`-offline`: blocks all but localhost).
  - `Online` – `LichessClient` actor (serial requests, 429 → 60 s, `Hussar/<version>` UA, Board
    API, streams), `LichessAuth` (PKCE, loopback redirect), `TokenStore` (Keychain),
    `LichessParse`, `StubTransport` (`-lichessStub`, in-process fake for UI tests). ChessCore only.
  - `OnlineUI` – `OnlineController` (sign-in, games, event stream with reconnect, wake resync,
    2-minute poll for correspondence turns, notifications, challenges, import of finished games),
    `OnlineGameController` (board, moves, clocks, notes – nothing else), `LichessScreen`.
    Must never import Engine, Maia or Coach (`scripts/check-fairplay.sh`, D9 UI test).
- `HussarUITests/` – XCUITest (real mouse events; use `click(forDuration:thenDragTo:)` for drags;
  read texts with `.text` – macOS reports them as value or label). Launch arguments: `-uitest`
  (in-memory store, no onboarding), `-uitestStore <dir>`, `-fastOpponent`, `-noLLM`,
  `-uitestHooks` (hidden solution elements for tests only), `-cardsDueNow`, `-recapNow`,
  `-demoPGN <file>` (+ `-demoLearn`: as a Learn game), `-reviewPGN <file>`, `-showOnboarding`, `-lichessStub`, `-offline`. Needs Automation Mode enabled
  without authentication on the Mac (done once by the owner).
- `spike/` – M0 evidence (Python/Swift); third-party sources and models there are git-ignored.

## Conventions
- English identifiers, comments, commits. UI text: `Text("English key", bundle: .l10n)`; every
  key needs a row in `l10n/strings.tsv` (checked).
- Never create a chesskit `Board` outside `GameState` (its lazy global tables are made
  thread-safe there).
- Online modules must not import Engine, Maia or Coach (`scripts/check-fairplay.sh`).
- Tests: Swift Testing in the package; XCUITest for flows. No real-time sleeps when a condition
  can be awaited.
