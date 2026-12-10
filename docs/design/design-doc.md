# Design Doc – Huszár / Hussar v1.0

Status: draft for Stop 2 · 2026-12-10 · Inputs: [GOAL](../GOAL.md), [PRD](../prd/sakk-prd.md),
ADR-0001…0006 (`../adr/`), [spike report](../spike/spike-report.md), [style guide](style-guide.md).

## 1. Architecture overview

```
Hussar.app (SwiftUI, macOS 27, Apple silicon; universal helper)
├── App target "Hussar"          scenes: main window, Settings, MenuBarExtra; DI container
└── Swift package "HussarKit"    (Packages/HussarKit)
    ├── ChessCore      chesskit-swift wrapper: Position, Move, SAN (EN/HU), PGN, Clock, GameRecord
    ├── Persistence    SwiftData models + AutosaveService          → ChessCore
    ├── Engine         StockfishService (actor, UCI subprocess)   → ChessCore
    ├── Maia           MaiaService (Core ML, sampler, delay)      → ChessCore
    ├── Coach          MotifDetector, ReviewService, FactBuilder,
    │                  LLMClient, GroundingValidator, Templates   → ChessCore, Engine
    ├── Training       PuzzleStore (SQLite), SRScheduler,
    │                  EndgameDrills, OpeningNames                → ChessCore, Engine
    ├── Online         LichessAuth (PKCE), LichessClient,
    │                  EventStream, OnlineGameModel               → ChessCore ONLY
    ├── BoardUI        BoardView, PieceLayer, ArrowLayer, animations → ChessCore
    ├── LocalUI        Learn/Practice/Review/Puzzles/Endgame screens → BoardUI, Engine, Maia, Coach, Training, Persistence
    └── OnlineUI       Lichess lobby, online game screen          → BoardUI, Online, Persistence (notes only)
```
`Online` and `OnlineUI` have no dependency path to `Engine`, `Maia`, `Coach` (ADR-0005);
`scripts/check-fairplay.sh` verifies this from `swift package show-dependencies --format json`.

## 2. Key flows

**Local game (Learn/Practice).** `LocalGameModel` (@Observable, MainActor) owns the
`GameRecord`. On the user's move: validate (ChessCore) → animate → autosave → if Learn, nothing
else; opponent turn → `MaiaService.move(history:, rating:)` on a background actor → delay 0.6–2.5 s
(scaled by position complexity) → animate. Hints (Learn only): `StockfishService.analyse(depth 14)`
→ `HintBuilder` tier 1 (motif category), tier 2 (piece/square), tier 3 (move + arrow). Takeback pops
two plies. "Why?" → FactBuilder on the position → Coach.

**Review.** After game end (local, or an imported Lichess PGN): Stockfish depth 16 per ply
(background, cancellable, progress) → classify by win-probability drop (inaccuracy ≥ 10 %,
mistake ≥ 20 %, blunder ≥ 30 %, Lichess-style curve) → rank by drop → top 3 explained first →
"Show more". Each explanation: FactBuilder (motifs + lines) → LLMClient → GroundingValidator
(retry once) → Templates fallback. "Retry your mistake" creates an SR card with the position
and the best move.

**Coach grounding** (ADR-0003). `FactSet` is a typed struct (moves with piece/from/to/role,
motifs, severity, side). The prompt is a localized JSON of it. The validator checks squares,
SAN, piece-on-square claims, ownership ("your X" must be the player's piece), numbers, HU
terminology, length. Recorded request/response fixtures drive the tests.

**"Where was I?"** On `didBecomeActive` after ≥ 30 min idle with a local game open: a 2–3 sentence
recap from FactSet(position summary: material, threats, last 3 moves) + the owner's latest note
(and coach chat summary). Lichess games: only the notes panel opens — no AI.

**Lichess.** `LichessClient` is an actor with a serial request queue, 429 → 60 s pause, User-Agent
`Hussar/<version>`. `EventStream` (one global `/api/stream/event`) reconnects with backoff and
resyncs `/api/account/playing` after wake (`NSWorkspace.didWakeNotification`). Each active game
opens `/api/board/game/stream/{id}` while visible or while it's the owner's move. Moves are
POSTed in UCI. Notifications via `UNUserNotificationCenter`; `MenuBarExtra` shows
"Your move: N". Launch at login: `SMAppService.mainApp`. Finished games → PGN export
endpoint → Persistence → review available.

**Background behaviour.** `ScenePhase`/`NSApplication` notifications drive an `ActivityGovernor`:
inactive → `StockfishService.stop()+quit` after 60 s, Maia idle, Coach refuses calls. Lichess
streams stay connected (needed for notifications).

## 3. Data model (SwiftData)
`Game` (id, mode, opponent, rating, timeControl, startFEN, pgn, result, createdAt, updatedAt,
isOpen), `PlyMeta` (gameID, ply, clockMs, evalCp?, classification?), `Note` (gameID?, text, date),
`CoachMessage` (gameID, role, text, lang, factsJSON, validated, source llm|template),
`ReviewItem` (gameID, ply, drop, explanationIDs), `SRCard` (kind puzzle|mistake, ref, ease,
interval, due, lapses), `PuzzleAttempt`, `PlayerRating` (estimate, rd, history), `Settings`
mirror. Bundled read-only SQLite: `puzzles(id, fen, moves, rating, popularity, nbPlays, themes)`
with FTS on themes, `openings(eco, name, epd)`.

## 4. Adaptive rating
Glicko-2-lite: start from onboarding (self-assessment + 5 calibration puzzles); update after each
local game (opponent = Maia rating) and puzzle (puzzle rating). Maia's rating = estimate + 100,
clamped 600–2600. Puzzle difficulty window: estimate −200…+200.

## 5. SR scheduler
SM-2 variant: grades again/hard/good/easy from solve outcome and time; missed puzzles and retried
mistakes enter with interval 1 day; daily queue limit 20.

## 6. Endgame drills
Fixed start positions (KQ–K, KR–K, K+P vs K key squares, opposition, Lucena-lite out of scope).
Stockfish defends at full strength; success = mate (or promotion/won-position for K+P) within a
move budget; tablebase not bundled (Stockfish suffices for these).

## 7. UI
Main window: sidebar (Play, Puzzles, Endgames, Lichess, History) + content. Game screen: board
(left, scales to window), right panel with tabs Moves / Coach / Notes (online: Moves / Notes
only). Board rendering: SwiftUI `Canvas` for squares/highlights + positioned piece views with
`matchedGeometryEffect`-free explicit offsets animated by `withAnimation(.spring(duration: 0.25))`;
arrows as animated `Path` trim. Pieces from SVG (asset catalog, preserves vector) or PDF. Reduce
Motion → opacity transitions only. Keyboard: type SAN in a move field (EN or HU letters); VoiceOver
label per square ("e4, white knight" / "e4, világos huszár").

## 8. i18n
String catalogs (`Localizable.xcstrings`) EN + HU, 100 % coverage checked by a test that loads
both and compares keys. Language override in Settings sets `AppleLanguages` for the app (applies
after relaunch; the coach language switches immediately).

## 9. Testing (maps to GOAL §7 and D1–D12)
- Swift Testing in each package target; fixtures in `Tests/Fixtures` (motifs ≥ 40 FENs, Maia
  parity 200 positions × 3 ratings with reference top-1 from the spike, LLM recorded responses,
  mocked Lichess HTTP via `URLProtocol`).
- XCUITest: onboarding, Learn game (hints + takeback), review, puzzle, resume after relaunch,
  online game without assistance controls (Lichess mocked by a launch argument that points the
  client at a local stub server).
- Offline test: `scripts/offline-test.sh` runs the UI suite with the stub disabled and
  `HUSSAR_NETWORK=off` (client refuses network) + checks the Lichess offline state; also a manual
  run with Wi-Fi off, output printed.
- Release: `scripts/release.sh` (adapted from MacCommander): archive, sign (Developer ID, hardened
  runtime, helper signed first), notarize (`notarytool`, keychain profile), staple, DMG, `spctl`.

## 10. Distribution and blackit
AGPL-3.0 repo on GitHub (after owner approval of the name). DMG on GitHub Releases; on blackit a
static download page + Sparkle-style appcast (Sparkle 2, EdDSA key in Keychain/`secrets/`) — the
blackit part is planned in milestone 6 and executed only through the deployer with approval.

## 11. Risks
| Risk | Mitigation |
|---|---|
| HU coach quality | model choice at Stop 2, ownership validator, templates fallback |
| Piece art consistency from image models | SVG output; if inconsistent, redraw cleanly as SVG paths from the chosen raster (documented) |
| Board API real games only verifiable by the owner | stubbed tests + owner checklist for D8 |
| SwiftData edge cases on relaunch | autosave tests + UI resume test |
| Bundle size | Maia 79M FP16 ~160 MB; Stockfish 105 MB; puzzles ~70 MB → ~400 MB DMG acceptable |
