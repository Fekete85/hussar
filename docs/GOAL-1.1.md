# GOAL 1.1 – Hussar: explaining coach, captured pieces, quick new game

Standing brief for version 1.1. Read it at the start and after every context compaction. It
builds on `docs/GOAL.md` (v1.0): every fixed decision there still holds (Swift/SwiftUI, macOS 27,
Stockfish 19, Maia-3, LM Studio with `qwen/qwen3.8-27b`, **the LLM never analyses chess – code
computes the facts**, **no assistance of any kind in Lichess games**, EN + HU, Higgsfield art,
AGPL-3.0, notarized releases). Owner feedback of 2026-12-10 after using 1.0.0.

## 1. Owner feedback → features

| # | Feedback (owner) | Feature |
|---|---|---|
| F1 | "When I ask for help, give alternatives too and explain why." | **Hint with alternatives.** Stockfish MultiPV 3 → the best move and up to 2 good alternatives (only those within a clear margin of the best; never a mistake). Each gets: arrows in distinct colours, a short "what it does" from code facts, and the honest ranking in words ("best", "also good", "playable but slower"). Tiers stay: 1 idea → 2 piece → 3 moves with alternatives. |
| F2 | "…and the plan we are carrying out." | **Plan.** From the best line (PV, 4–6 plies) and position features computed in code, a 2–3 sentence plan: what we aim for in the next moves (e.g. develop the bishop, castle, put a rook on the open file, attack f7). Shown in the hint card and on a "Plan" button in Learn games; the owner's own note ("my plan: …") is shown next to it for comparison. |
| F3 | "When I ask Why?, it says it was the best move but doesn't answer why." | **Real "Why?" answers.** Every move gets an explanation of its *purpose*, also when it was the best: threats it creates, what it defends, which opponent idea it stops (null-move threat before/after), development, centre control, king safety, open lines, pawn structure; plus why the most natural alternative is worse (refutation from the engine line). Also "Why did Maia play that?" for the opponent's last move. |
| F4 | "Captured pieces could be shown, e.g. collected outside the board." | **Captured-pieces trays** beside the board (each side's captures), sorted by value, with the material balance ("+2"). The capture animation ends with the piece flying into the tray (Reduce Motion: fade into the tray). Also in review, puzzles (when applicable) and Lichess games (it is information, not assistance). Restored correctly after takeback and relaunch. |
| F5 | "When the game ends, a button to start a new game straight away." | **Quick new game** on the game-end card: "New game" with the same settings, "Swap colours", plus the existing "Review" and "Close". Lichess games: "New game, same time control" (a new seek) and "Back to lobby". |

### Owner decisions (2026-12-10, before the start)
| Topic | Decision |
|---|---|
| Captured pieces (F4) | **Above and below the board**: the opponent's captures above, the owner's below (flipped with the board), material balance (+N) beside them |
| Hint (F1–F2) | **Tier 3 = best move + at most 2 genuinely good alternatives** (distinct arrow colours, each with a "why"); "only one good move here" when that is the case; **the plan in the same card**, plus a separate "Plan" button |
| Why? (F3) | **Two buttons**: "Why my move?" (purpose; if weaker: what was better and why) and **"Why that move?"** about the opponent's last move (what it threatens, what it aims at) |
| v1.0 closure | The owner confirmed the installed 1.0 works (D12 ✓). **The live Lichess test (v1.0 D8) moves into 1.1 as E11.** |

## 2. Rules for the new explanations (grounding)

- New fact types in code (Coach module): `MovePurpose` (threats created, pieces defended, opponent
  threat stopped, development, centre squares, castling/king safety, open file, pawn structure
  change), `Candidate` (move, ranking word, purpose, refutation line if worse), `PlanFacts`
  (PV moves, goals derived from features along the line).
- Every new fact type has a fixture test (≥ 30 positions in total for purposes and plans) and is
  covered by the grounding validator (squares, moves, piece-on-square, ownership, numbers).
- LLM text first; one retry; then EN/HU templates. Templates must read naturally (the owner
  rated 1.0's Hungarian as acceptable; aim higher: no invented words, correct ownership).
- No help of any kind in Lichess games, and no hints or "why" in Practice games until they end.

## 3. Process (vault rules, size M)

Announce: **"Méret: M → flow: design note [Stop] → phases → release."**

1. Status card `01_Memory/folyamatban/sakk-08-v11.md` (`szulo: "[[sakk]]"`), updated after every step.
2. **Design note** `docs/design/v1.1-coach-and-board.md`: fact types, hint/plan UI, tray layout,
   end-card flow, test plan; plus 2 screenshots/mock-ups of the hint card with alternatives and
   of the trays (EN + HU). **[Stop]** one AskUserQuestion: approval of the design note (the main
   choices are already decided above; ask only what the design work newly raises). Approval =
   batch approval for the phases.
3. Phases (each: implement, tests, EN/HU screenshots inspected, commit, separate push, LOG entry):
   1. Coach facts: `MovePurpose`, `Candidate`, `PlanFacts` + validator + templates + fixtures.
   2. Hint with alternatives and plan; real "Why?" (own move and opponent's move).
   3. Captured-pieces trays + capture flight into the tray; quick new game on the end card.
   4. Release 1.1.0: notarized DMG, install in /Applications, GitHub release (approved in advance
      by this goal), README/ASSETS/CHANGELOG updated.
4. Escalate (stop and ask) as in GOAL.md §6: failing check after two fix attempts, scope change,
   any server change (blackit stays a separate later task), the owner's hands.

## 4. Definition of Done (1.1)

| # | Item | Check |
|---|---|---|
| E1 | Build | Release build, 0 errors, 0 warnings in project code (arm64 app + universal Stockfish, as decided for 1.0) |
| E2 | Tests | `scripts/test.sh` exit 0, count printed (more than 1.0's 89) |
| E3 | Alternatives | Unit + UI test: a hint shows the best move and ≥ 1 alternative with arrows, ranking words and a "why"; positions with a single good move show no fake alternatives |
| E4 | Plan | Fixture test: plans for ≥ 10 positions pass the validator in EN and HU; UI test shows the plan in a Learn game |
| E5 | Why? | Fixture test: for ≥ 15 best moves the answer states a purpose (not "it was the best move"); for ≥ 5 weaker moves it names the refutation; the live LM Studio check (`HUSSAR_LIVE_LLM=1`) prints EN + HU texts, all validator PASS |
| E6 | Trays | UI test: captures appear in the right tray with the right material balance; correct after takeback and after relaunch; capture flight verified with and without Reduce Motion (screenshots) |
| E7 | Quick new game | UI test: after a finished Learn game, "New game" starts a new game with the same settings in one click; "Swap colours" swaps |
| E8 | Fair play | `scripts/check-fairplay.sh` PASS; the online UI test still finds no hint/why/plan/alternative control in a Lichess game |
| E9 | Look and performance | EN + HU screenshots of the changed screens reviewed; `PerformanceUITests` still green (120 Hz, p99 ≤ 17 ms) |
| E10 | Release | Notarized, stapled 1.1.0 DMG (`spctl -a -vv` accepted), installed in /Applications, GitHub release published, and **the owner confirms** the new features work on their Mac |
| E11 | Lichess live (v1.0 D8) | **The owner confirms** a real rapid game and a correspondence move played through the installed 1.1.0, with a "your move" notification and the menu bar count; the finished game appears in History and its review opens |

Print the E1–E11 table with the exact command/check and observed result for each item in one final
message; then the closing LOG entry and the status card set to `kesz`.

## Starting command

```
/goal Build Hussar 1.1 exactly as specified in 20_Projects/sakk/.src/docs/GOAL-1.1.md (on top of docs/GOAL.md, whose fixed decisions still hold). Read both before starting and again after every context compaction. Process: design note first, then one Stop as a single AskUserQuestion with the open choices, waiting for the owner's answer; after approval run the phases autonomously. Keep the vault rules: update 01_Memory/folyamatban/sakk-08-v11.md after every step, a LOG.md entry after every phase, English commit messages, commit and push as separate commands, no server change without the owner's explicit approval. Never give any AI assistance in Lichess games, and no hints in Practice games before they end. The LLM only words facts computed in code; every new explanation goes through the grounding validator with a template fallback. The goal is met only when one final message prints the GOAL-1.1.md Definition of Done table E1-E11 with, for every item, the exact command or check run and its observed passing result, and the owner has confirmed in this conversation that the installed notarized 1.1.0 build works on their Mac, including the live Lichess test (E11). The goal is impossible if the owner rejects the plan at the Stop or declares the project stopped. Or stop after 150 turns.
```

## Change log
- 2026-12-10 – First version, from the owner's feedback on 1.0.0.
- 2026-12-10 – Owner decisions added (trays above/below, hint = best + ≤ 2 alternatives + plan,
  two Why buttons); v1.0's D8 moved here as E11.
- 2026-12-10 – [Stop] (owner): design note `docs/design/v1.1-coach-and-board.md` approved (batch
  approval for the phases); natural alternative = Maia's likely move; alternative margins < 0.05 /
  < 0.10; trays in puzzles but not in endgame drills.
- 2026-12-10 – Phase 3 (owner): the trays add ~1 % frame hitches in the 450 ms-per-move performance
  demo (baseline 0.8–1.6 %, now 2.2–2.6 %; p99 and max unchanged); the PerformanceUITests hitch limit
  goes from 2 % to 3 %. E9's 120 Hz and p99 ≤ 17 ms stay.
- 2026-12-10 – Not needed after all: the cost was a GeometryReader around the board; with a plain
  VStack the demo is back at 0.8–1.2 % hitches, so the limit stays 2 %.
- 2026-12-10 – E11 found a sign-in bug in 1.1.0 (redirect to localhost:0). Owner: fix released as
  **1.1.1** (new GitHub release); E10 and E11 refer to the installed 1.1.1.
- 2026-12-10 – During E11 (owner): a Review button on the Lichess end card (analysis after the game is
  allowed by GOAL.md §2); raw network errors replaced by short messages. Released as 1.1.3 with the
  1.1.2 sign-in page; E10/E11 refer to the installed 1.1.3.
