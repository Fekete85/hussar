# Work plan – Huszár / Hussar v1.0

Status: draft for Stop 2 · 2026-12-10 · Design: [design-doc](../design/design-doc.md)
Approval of Stop 2 = batch approval to execute M1–M6 autonomously (GOAL §6.4). Escalations per
GOAL §6 still apply (GitHub push to a new remote, blackit, owner's hands).

Each milestone ends with: tests + quality checks green → screenshots EN+HU inspected (UI
milestones) → commit (English) → separate push (once the remote exists) → status card →
journal-keeper LOG entry → vault generators.

| # | Milestone | Deliverables | Exit check (evidence printed) | DoD |
|---|---|---|---|---|
| M1 | App shell, board, animations, i18n, persistence | Xcode project + HussarKit targets (ChessCore, Persistence, BoardUI, empty others), app shell with sidebar, 2D board with click/drag, legal dots, highlights, promotion picker, flip, coordinates, all move animations + Reduce Motion, SAN EN/HU, PGN, autosave/restore, EN/HU catalogs, placeholder art | unit tests (SAN, PGN round trip, clock/resume), fair-play dependency script, screenshots EN/HU | D1 (partial), D9 (script) |
| M2 | Learn/Practice vs Maia | Core ML model in bundle (79M default), MaiaService + sampler + delay, Stockfish helper + EngineService, Learn (hints tiers, takeback, notes), Practice (clocks), adaptive rating, game-end card | Maia parity test (≥ 99 % on fixture), engine integration test, UI test Learn game with hints + takeback | D3, D4 |
| M3 | Review, coach, hallucination guard | MotifDetector (≥ 40-fixture test), ReviewService, FactBuilder, LLMClient (LM Studio, ttl, reasoning off), GroundingValidator (+ ownership), HU/EN templates, coach panel + chat "why?", "Where was I?", retry-your-mistake card, onboarding LM Studio check | validator + motif tests, recorded LLM fixtures, review of a fixture game EN/HU, fallback with LM Studio stopped, UI test review, UI test resume | D5, D6 |
| M4 | Puzzles, SR, endgames | Puzzle SQLite build script (≤ 2000, pop ≥ 80, ≥ 500 plays), puzzle screen with theme/level filter, SR scheduler + queue, endgame drills (KQ–K, KR–K, K+P), openings names, onboarding calibration puzzles | SR tests, puzzle UI test, endgame drill test | D7 |
| M5 | Lichess, notifications, menu bar | PKCE sign-in/out + Keychain, client (serial queue, 429), event stream + wake resync, seeks (rapid/classical/correspondence), challenges (send/accept, unlimited if accepted), multi correspondence games, online game screen (no assistance), notifications, MenuBarExtra "Your move: N", launch at login, auto-import finished games | mocked HTTP tests incl. 429, online UI test (no hint/analysis controls), offline state; **owner plays a real rapid game + a correspondence move** | D8, D9, D10 |
| M6 | Final art, sounds, a11y, performance, release | Higgsfield final pieces/board/icon/coach/illustrations/sounds + ASSETS.md, VoiceOver labels, keyboard SAN entry, 120 Hz profiling, licence files + About, release script (sign, notarize, staple, DMG), GitHub repo + release (after approval), blackit page/appcast (deployer, approval), install in /Applications | full test suite count, Release build 0 warnings, `spctl -a -vv`, screenshots of every screen EN/HU, **owner confirms the installed build** | D1, D2, D11, D12 |

Order and dependencies: M1 → M2 → M3 → M4 → M5 → M6 (M5 needs only M1; it may run before M4 if
the owner is available for the live Lichess check). Each milestone gets a status card
`01_Memory/folyamatban/sakk-NN-<part>.md` and task notes in `docs/plans/tasks/`.
