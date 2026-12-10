# sakk (working name)

A native macOS app for learning and playing chess. It plays like a human at your level (Maia-3),
analyses your games (Stockfish 19) and explains your mistakes in English or Hungarian with a
local LLM (LM Studio). Everything runs offline, except online play on Lichess.

**Status:** M0 spike done (see [docs/spike/spike-report.md](docs/spike/spike-report.md)); PRD and ADRs await approval. The app is not built yet. See [docs/GOAL.md](docs/GOAL.md) for the scope,
the decisions and the Definition of Done.

## Planned stack

- Swift + SwiftUI, macOS on Apple silicon
- `chesskit-swift` for the chess rules, and Stockfish 19 over UCI
- Maia-3 converted to Core ML
- LM Studio's OpenAI-compatible API on `localhost:1234`
- The Lichess Board API (OAuth2 PKCE) for online games

Build and run instructions will be added once the app exists.
