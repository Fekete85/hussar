# M0 spike report – sakk

Date: 2026-12-10 · Machine: BlackMac (Apple M5 Max, 36 GB), macOS 27.2.1, Xcode 27.2, Swift 6.4.2
Code: `spike/` (sources and fixtures committed; third-party sources, models and binaries ignored).

## 1. Stockfish 19 – PASS
- Source tag `sf_19` (edb0d9d). `make -j12 macos-lipo COMP=clang` → universal binary in 36 s
  (PGO for arm64, embedded NNUE `nn-1a298aa575a0.nnue`), 105 MB.
- `lipo -archs` → `x86_64 arm64`. (x86_64 slice not executed: Rosetta is not installed.)
- Swift UCI driver (`spike/stockfish-uci/main.swift`, `Process` + pipes):
  ```
  ENGINE: id name Stockfish 19
  handshake 1061 ms
  startpos: bestmove e2e4 ponder c7c5 | score cp 31 | 137 ms
  scholar-mate-threat: bestmove g7g6 ponder h5f3 | score cp 22 | 145 ms
  KQ-K: bestmove d1d7 ponder e5f6 | score mate 7 | 10 ms
  exit 0
  ```

## 2. Maia-3 → Core ML – PASS
- Weights `UofTCSSLab/Maia3-{5M,23M,79M}`; **licence AGPL-3.0** (code and weights).
- `spike/maia/convert.py`: TorchScript trace → coremltools 9.0 ML Program, FP16, macOS 15 target.
  Attention/RMSNorm/Elo embedding re-expressed with plain ops (static batch 1); the reference is the
  **unmodified upstream** PyTorch model (torch 2.7.0).
- 200 human-like positions (Maia self-play with sampling, 800–2000) × ratings 800/1500/2200:

  | Model | 800 | 1500 | 2200 | Total | Core ML median / p95 |
  |---|---|---|---|---|---|
  | 5M | 198/200 | 200/200 | 200/200 | **598/600 = 99.67 %** | 0.5 / 0.5 ms |
  | 23M | 199/200 | 200/200 | 199/200 | **598/600 = 99.67 %** | 0.9 / 1.0 ms |
  | 79M | 200/200 | 198/200 | 200/200 | **598/600 = 99.67 %** | 2.0 / 2.7 ms |

  The 2 misses per model are near-ties in FP16. Recommendation: 79M.

## 3. LLM explanations – PASS technically, Hungarian quality → owner rating
- LM Studio 1234, `qwen/qwen3.6-35b-a3b` (MLX 4-bit). Reasoning must be off:
  `"reasoning_effort": "none"` (otherwise the whole budget goes to thinking and `content` is empty).
- 15 positions: real beginner mistakes (Maia-800 sampled move with Stockfish drop ≥ 150 cp).
  Facts are code-computed and semantic (no centipawns). Strict validator (squares, SAN moves,
  piece-on-square claims, numbers, HU colour terms) with one retry.
- Result: **EN 15/15, HU 15/15 validator pass; latency median 0.9 s, max 1.5 s.**
- Observations: EN reads well. HU is understandable but has defects the validator cannot catch:
  typos ("komó", "elvetteed", "bástyaoddal"), occasional wrong side ("a sötét királynak" when it is
  white's king), stiff phrases ("lógva maradt", "önként adod át a bábukat").
  Samples: `spike/llm/results-qwen_qwen3.6-35b-a3b.json`.
- Second model: `Qwen3.8-27B-MLX-4bit` is still downloading in LM Studio (partial files), so no
  comparison yet. Mitigations if HU is rated poor: compare it when complete; add a HU style
  example in the prompt; template fallback for HU.

## 4. Lichess – PASS
- `spike/lichess/main.swift`: PKCE S256 with a loopback redirect (`http://localhost:8765/`),
  unregistered client id, scopes `board:play challenge:read challenge:write`, User-Agent
  `sakk/0.0-spike`. The owner signed in in the browser. Output:
  ```
  PKCE: authorization code received (state matched)
  Token exchange: HTTP 200, expires_in 31536000 s
  Keychain: add ok, read back matches
  GET /api/account: HTTP 200, user <owner>
  GET /api/account/playing: HTTP 200, ongoing games 0
  GET /api/stream/event: HTTP 200, connected; listening 45 s (keep-alive lines are empty)
  Event stream closed after 45 s
  Token revoked: HTTP 204; Keychain item deleted
  ```
- Not yet exercised: a real game over the Board API (that is D8 in milestone 5).
- Docs (OpenAPI spec): unregistered PKCE clients allowed, tokens ≈ 1 year, no refresh tokens.
  Board API: seeks rapid/classical/correspondence (days 1,2,3,5,7,10,14); direct challenges also
  blitz; **unlimited direct challenge exists** (no clock, no days). One global event stream at a
  time; one request at a time; 429 → wait ≥ 60 s.

## Summary
| Check | Result |
|---|---|
| Stockfish 19 universal + Swift UCI | PASS |
| Maia-3 Core ML parity ≥ 99 % | PASS – 99.67 % (5M, 23M, 79M) |
| Maia-3 licence | AGPL-3.0 → decision at Stop 1 (ADR-0006) |
| LLM EN/HU from facts, validator, latency | PASS 15/15 + 15/15, 0.9 s median; HU quality → owner rating |
| Lichess PKCE + Keychain + event stream | PASS |

## Addendum (after Stop 1): Hungarian model comparison
Same 15 positions, same improved prompt (HU style example, "you = your colour" rule).

| Model | EN pass | HU pass | Latency median / max | HU observations |
|---|---|---|---|---|
| qwen/qwen3.6-35b-a3b | 15/15 | 15/15 | 0.9 / 25.3 s (one cold start) | fluent, but invented words ("bábukeltetés", "királyrokkadás", "átvilágítás") |
| qwen/qwen3.8-27b | 15/15 | 15/15 | 3.3 / 4.8 s | shorter, cleaner; twice swaps ownership ("a bástyádat elcsaptad", "b4-es gyalogod"), once an invented mate threat |

Neither is clearly better; the owner chooses at Stop 2. Follow-up in the build: an ownership
check in the validator (claims "your X" must be the player's piece on that square).
