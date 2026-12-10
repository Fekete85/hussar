# ADR-0003 – The LLM only verbalises code-computed facts

Status: proposed (Stop 1) · 2026-12-10

## Context
LLMs lose track of the board. The coach must never state a false move, square or piece.

## Decision
1. Code computes a **fact set** per explanation: side, played move (piece/from/to), better move
   (piece/from/to, capture, check), opponent's best reply, severity word, hanging pieces,
   forks/pins/skewers/discovered attacks/mate threats/back-rank (motif detector), material change.
   No raw centipawns are sent.
2. `CoachService` sends the facts (localized: HU piece letters K V B F H, "világos/sötét") to LM
   Studio (`/v1/chat/completions`, `reasoning_effort: "none"`, `ttl` set, temperature 0.3).
3. **Validator**: every square, SAN move, explicit piece-on-square claim and number in the text
   must come from the fact set; HU text must not use "fehér/fekete"; minimum length. On failure
   retry once, then use the **template fallback** (EN/HU sentences built from the same facts).
4. No LLM call when the app is inactive, nor in any Lichess game.

## Evidence (M0)
15 real beginner mistakes (Maia-800 moves, Stockfish drop ≥ 150 cp), EN and HU: validator pass
15/15 and 15/15, latency median 0.9 s, max 1.5 s (qwen3.6-35b-a3b, reasoning off).
Earlier, a lenient validator passed hallucinations ("rook to h5" for a pawn move) → the strict
validator above is the baseline. Residual risk: wrong-side wording and HU grammar → owner rating.

## Consequences
+ The app is useful without the LLM; the LLM only improves tone.
− Validator is heuristic; it catches location errors, not every logical error → keep facts
  explicit and prose short (2–3 sentences).
