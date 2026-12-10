# ADR-0006 – Licence and distribution

Status: **accepted – option B + blackit** (owner, Stop 1, 2026-12-10)

## Facts
- Stockfish 19: **GPL-3.0**. Shipped as a separate helper binary (ADR-0001).
- Maia-3 code and weights: **AGPL-3.0** (GitHub `CSSLab/maia3` LICENSE; Hugging Face model cards
  "License: AGPLv3"). The converted Core ML model is a derivative of the weights and runs in-process.
- chesskit-swift / chesskit-engine: MIT. Lichess puzzles and `chess-openings`: CC0.
- GPL-3 §13 / AGPL-3 §13 allow combining the two; the combined work is under AGPL-3 terms for
  the Maia part.

## Options
| Option | Obligations | Fits |
|---|---|---|
| **A. Private use** (owner's Macs only, never handed to others) | None in practice: the GPL/AGPL obligations trigger on conveying to others. Notarization does not convey. | The brief ("the owner") |
| **B. Open source, AGPL-3.0** (public GitHub repo, DMG on GitHub Releases or blackit) | Publish complete source incl. conversion script; DMG must carry licence texts and a source offer/link. | Sharing with friends/the public |
| C. Closed-source public distribution | **Not allowed** with Maia-3 weights inside (AGPL) and Stockfish (GPL). | – |

## Decision (Stop 1)
The owner chose **open source under AGPL-3.0 on GitHub, plus a download page / update feed on
blackit**. The repository is created and pushed only after the owner approves the repo name and
visibility; every blackit change goes through the deployer with its own approval. The bundle
carries `LICENSE` (AGPL-3.0), `THIRD_PARTY_NOTICES` (Stockfish GPL-3, Maia-3 AGPL-3, chesskit MIT,
Lichess data CC0) and a "Source code" link in About.

## Original proposal
A for v1.0, written so that B is possible later without rework: keep `THIRD_PARTY_NOTICES`
and licence texts in the bundle from day one, keep the Maia conversion script in the repo.
