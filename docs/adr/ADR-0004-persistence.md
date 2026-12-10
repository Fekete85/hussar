# ADR-0004 – Persistence: SwiftData for app state, read-only SQLite for bundled datasets

Status: accepted (Stop 1) · 2026-12-10

## Decision
- **SwiftData** store in Application Support for games (PGN + per-ply metadata), notes, coach
  messages, review results, rating estimate, spaced-repetition cards, settings mirror.
- Autosave after every move and on `willResignActive`/`willTerminate`; the open game id is kept
  so a relaunch restores board, clock state, notes and coach history exactly.
- **Bundled read-only SQLite** (via GRDB or raw SQLite3) for the Lichess puzzle subset and the
  `chess-openings` table; copied nowhere, opened read-only from the bundle.
- Secrets only in the Keychain (Lichess token).

## Consequences
+ Simple, testable, no server. − SwiftData migrations must be versioned from v1.0.
