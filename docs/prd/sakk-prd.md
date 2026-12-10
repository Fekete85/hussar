# PRD – Huszár / Hussar v1.0 (macOS chess trainer and player)

Status: approved at Stop 1 (decisions in GOAL.md) · 2026-12-10 · source of truth for scope: [GOAL.md](../GOAL.md)

## 1. Problem and user
One user: the owner, an adult **beginner who knows the rules**. They want to get better at chess
without being rushed, often while working, leaving a game open for hours. Existing tools are
either strong engines that do not explain, or online sites that are clock-driven and in English
only. The owner also wants to play real people on Lichess, with a guarantee that the app never
helps during those games.

## 2. Goals (v1.0)
| # | Goal | Measure |
|---|---|---|
| G1 | Play a human-like opponent at the owner's level, offline | Maia-3 at 600–2600, adaptive rating; Core ML parity ≥ 99 % (D3) |
| G2 | Understand mistakes in EN or HU | Review explains the 3 key mistakes; validator-passed LLM text or template fallback (D6) |
| G3 | Train tactics and basic endgames | Puzzles by theme/level, spaced repetition, KQ–K/KR–K/K+P drills (D7) |
| G4 | Play people on Lichess, fair play guaranteed | Rapid/classical/correspondence via Board API; no assistance reachable in online games (D8, D9) |
| G5 | Fit around work | No clock in Learn mode; autosave/resume; "Where was I?"; menu bar count; notifications (D5) |
| G6 | Beautiful, calm, animated | One original 2D theme (Higgsfield art), 120 Hz animations, Reduce Motion (D11) |

## 3. Non-goals (v1.0)
Windows/iOS, 3D or theme picker, opening repertoire trainer, own server or P2P, bullet/blitz
seeks, engine assistance in any Lichess game, cloud sync, multi-user profiles.

## 4. User stories (acceptance in brackets)
1. *Learn game.* I start a game vs Maia without a clock, ask for a hint in three tiers, take a
   move back, ask "why?", write my plan. [UI test D4]
2. *Practice game.* I pick a rating and an optional clock; no help during the game; full review
   after. [UI test]
3. *Review.* After any game I see inaccuracies/mistakes/blunders; the coach explains the top 3
   first, in my language; "show more"; I can turn a mistake into a puzzle. [D6]
4. *Resume.* I quit mid-game, relaunch, and find the same position, notes and coach history;
   after an idle period the app offers a 2–3 sentence recap (local games only). [D5]
5. *Puzzles.* I filter by theme and difficulty near my level; missed puzzles come back on a
   spaced-repetition schedule. [D7]
6. *Endgames.* I practise KQ–K, KR–K and key K+P endings against Stockfish. [D7]
7. *Lichess.* I sign in once (PKCE), seek a rapid/classical/correspondence game or challenge a
   friend, play several correspondence games, get notified when it is my move, see "Your move: N"
   in the menu bar; a finished game is imported for review. [D8]
8. *Fair play.* During any Lichess game no hint, analysis, Maia or coach control exists. [D9]
9. *Offline.* Without network every feature except Lichess works; Lichess shows a friendly
   offline state. [D10]
10. *Onboarding.* Language, self-assessment + 5 calibration puzzles, LM Studio check with how-to.

## 5. Functional requirements
See GOAL.md §3–§5 (modes, features, look and feel); they are adopted in full and not repeated here.

## 6. Non-functional requirements
- Apple silicon, macOS ≥ 27; 120 Hz animations; engine/model work off the main thread.
- Fully offline except Lichess; no telemetry; User-Agent `Hussar/<version>` only.
- Lichess token only in the Keychain; one Lichess request at a time; 60 s back-off on 429.
- When inactive: Stockfish stopped, Maia idle, no LLM calls; LLM requests carry LM Studio `ttl`.
- Bundle size target: < 600 MB (Stockfish ~105 MB universal, Maia-3 79M FP16 ~160 MB, puzzles DB).

## 7. Risks (after M0)
| Risk | Status |
|---|---|
| Maia Core ML parity | **Retired**: 99.67 % on 600 checks, 3 sizes |
| Stockfish 19 build/UCI | **Retired**: universal binary, Swift UCI driver |
| Hungarian LLM quality | **Open**: understandable, occasional errors → owner rating at Stop 1; template fallback + validator mitigate |
| Licences (GPL-3 Stockfish + AGPL-3 Maia-3) | **Decided**: open source AGPL-3.0 (ADR-0006) |
| Lichess Board API limits | Known: seeks rapid/classical/correspondence; direct challenges also blitz and unlimited |
