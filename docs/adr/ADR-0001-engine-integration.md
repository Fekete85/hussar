# ADR-0001 – Stockfish 19 as a bundled UCI subprocess

Status: proposed (Stop 1) · 2026-12-10

## Context
The app needs a strong analysis engine for review, hints (Learn mode only), endgame drills and
the motif facts. Stockfish 19 is GPL-3. Options: (a) link Stockfish as a library inside the app
process (chesskit-engine style), (b) ship the binary and drive it over UCI from a subprocess.

## Decision
(b) **Ship the universal `stockfish` binary in `Contents/Helpers/`, signed with the app (hardened
runtime), and drive it over UCI** from an actor `EngineService` (stdin/stdout pipes, line parser,
one search at a time, `stop` + cancellation). We adapt the UCI parsing ideas from
`chesskit-engine` (MIT) but not its bundled Stockfish 17.

## Evidence (M0)
`make macos-lipo` builds x86_64+arm64 in 36 s (embedded NNUE). A Swift driver gets
`id name Stockfish 19`, depth 18 in ~140 ms, KQ–K `mate 7`.

## Consequences
+ Process isolation: a crash or hang cannot take down the UI; easy to kill when inactive.
+ GPL-3 obligations stay clean: a separate program communicating over pipes ("aggregate").
+ Upgrading Stockfish = replacing one binary.
− ~105 MB binary (embedded net); 1 s cold start → start lazily, keep warm while active.
