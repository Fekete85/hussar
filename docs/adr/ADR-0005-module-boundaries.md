# ADR-0005 – SPM module boundaries enforce fair play

Status: accepted (Stop 1) · 2026-12-10

## Decision
One Xcode app target plus a local Swift package `SakkKit` with separate targets:

| Target | Depends on | Contents |
|---|---|---|
| `ChessCore` | chesskit-swift | board model, SAN localization, PGN, clocks |
| `Engine` | ChessCore | Stockfish UCI service |
| `Maia` | ChessCore | Core ML opponent |
| `Coach` | ChessCore, Engine | motif detector, review, LLM client, validator, templates |
| `Training` | ChessCore, Engine | puzzles, spaced repetition, endgame drills |
| `Online` | ChessCore **only** | Lichess OAuth, Board API client, event stream, online game UI model |
| `Persistence` | ChessCore | SwiftData models |
| `UI` (app) | all | screens; online screens come from `OnlineUI`, which imports only `Online` and shared views |

`Online`/`OnlineUI` **cannot import** `Engine`, `Maia` or `Coach`: SPM fails the build. A script
test (`scripts/check-fairplay.sh`) also greps the package graph (`swift package
show-dependencies`) and fails on a forbidden edge. A UI test checks that no hint/analysis control
exists during an online game. Post-game review imports the finished PGN into the local review
flow (allowed by GOAL after the game ends).
