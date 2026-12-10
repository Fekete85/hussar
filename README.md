# Huszár / Hussar

A calm native macOS app for learning and playing chess. It plays like a human at your level
(Maia-3), analyses your games (Stockfish 19) and explains your mistakes in English or Hungarian
with a local LLM (LM Studio). Everything runs offline, except online play on Lichess.
Licence: **AGPL-3.0** (see [LICENSE](LICENSE); Maia-3 weights are AGPL-3.0, Stockfish GPL-3.0).

**Version 1.1 ([changelog](CHANGELOG.md), [brief](docs/GOAL-1.1.md), [design](docs/design/v1.1-coach-and-board.md)):** hints show the
best move and up to two genuinely good alternatives (numbered arrows, "best / also good / playable but
slower", what each move does) and the likely plan, also on its own **Plan** button next to your own
note; the coach answers **"Why my move?"** (its purpose; if weaker, the refutation and the better
move; if good, why the natural alternative is worse) and **"Why that move?"** about the opponent's
last move. All facts come from code; the LLM only words them and every text is validated. Captured
pieces collect in **trays above and below the board** with the material balance (+N); a captured
piece flies into its tray (Reduce Motion: it fades). The game-end card starts a **new game with the
same settings** or with **colours swapped** in one click; after a Lichess game, its review (analysis only
once the game is over), a new seek with the same time control, or back to the lobby.

**Version 1.0:** animated 2D board, English/Hungarian UI and notation, autosave and
resume; play Maia-3 (600–2600 or adaptive) in Learn mode (no clock, three-tier hints, takeback,
coach chat, notes) or Practice mode (optional clock, no help); post-game review that explains the
biggest mistakes with grounded LLM text or built-in templates; "Where was I?" after a break;
334 k Lichess puzzles by theme and level, a spaced-repetition queue (missed puzzles and your own
mistakes), endgame drills against Stockfish, onboarding with calibration puzzles; Lichess play
(PKCE sign-in, rapid/classical/correspondence seeks, friend challenges incl. unlimited, several
correspondence games, notifications, "Your move: N" in the menu bar, open at login, finished
games imported for review) with no assistance of any kind during online games. Sounds per piece
(a rook slides, a knight gallops), a capture animation, keyboard move entry, VoiceOver labels,
measured 120 Hz animations, licences and About with the source link, notarized DMG
([work plan](docs/plans/work-plan.md), [scope](docs/GOAL.md)).

## Requirements
- macOS 27 on Apple silicon, Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build and run
```sh
scripts/fetch-models.sh                 # builds Stockfish 19 and converts Maia-3 into Models/ (once)
scripts/build-puzzles.sh                # Lichess puzzles + opening names → Models/puzzles.sqlite (once)
xcodegen generate                       # writes Hussar.xcodeproj from project.yml
xcodebuild -project Hussar.xcodeproj -scheme Hussar -derivedDataPath build/dd build
open build/dd/Build/Products/Debug/Hussar.app
```

The coach needs no network: it talks to LM Studio on `localhost:1234` (Settings → Coach;
default model `qwen/qwen3.8-27b`). Without LM Studio it uses built-in EN/HU explanations.

## Tests
```sh
scripts/test.sh          # l10n + fair-play checks, Swift package tests, XCUITest UI tests
scripts/test.sh --unit   # without the UI tests (they take over the mouse)
```
Prints one `RESULT:` line with the test counts.

## Other scripts
- `scripts/fetch-models.sh [--force]` – Stockfish 19 (pinned tag, universal) and Maia-3 79M
  (pinned commit, converted with `tools/maia/convert.py`, parity printed) into `Models/`
- `scripts/build-puzzles.sh` – downloads the Lichess puzzle CSV (CC0), keeps rating ≤ 2000,
  popularity ≥ 90, ≥ 1000 plays, the 25 000 most played per 100-point band; adds chess-openings
- `HUSSAR_LIVE_LLM=1 swift test --filter LiveCoach` (in `Packages/HussarKit`) – reviews a fixture
  game with the real LM Studio in EN and HU, prints every text and validator result, re-records
  the fixture the normal suite replays
- `scripts/screenshots.sh` – window-only screenshots of the main screens, EN and HU
- `scripts/shot.sh <name> <en|hu> [-- app args]` – window screenshot into `build/shots/`
- `scripts/make-icons.sh` – app icon from the Higgsfield source (see [ASSETS.md](ASSETS.md))
- `scripts/tools/split_pieces.py` – splits the piece sheet SVG into 12 board-ready SVGs
- `scripts/tools/l10n.py build|check` – String Catalog from `l10n/strings.tsv` / missing keys
- `scripts/package.sh` – Release build (universal), Developer ID signature with hardened runtime,
  notarization, staple, DMG (`build/Hussar-X.Y.Z.dmg`)
- `scripts/check-fairplay.sh` – online modules must not reach engine, Maia or coach
- `scripts/offline-test.sh` – D10: the app with all network blocked except localhost

## Layout
See [CLAUDE.md](CLAUDE.md) for the code layout and conventions, `docs/` for the PRD, ADRs,
design doc, spike report and style guide.
