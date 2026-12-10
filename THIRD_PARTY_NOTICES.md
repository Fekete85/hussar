# Third-party notices

Huszár / Hussar is free software under the **GNU Affero General Public License v3.0**
(`LICENSE`). Source code: https://github.com/Fekete85/hussar. It bundles:

| Component | Version / source | Licence | How it is used |
|---|---|---|---|
| Stockfish | 19 (tag `sf_19`), https://github.com/official-stockfish/Stockfish | GPL-3.0 (`Licenses/Stockfish-GPL-3.0.txt`) | Unmodified, built by `scripts/fetch-models.sh`, shipped as a separate program (`Contents/MacOS/stockfish`) and driven over UCI |
| Maia-3 79M weights and model code | https://github.com/CSSLab/maia3 (commit `1e13597`), https://huggingface.co/UofTCSSLab/Maia3-79M | AGPL-3.0 (`Licenses/Hussar-and-Maia3-AGPL-3.0.txt`) | Converted to Core ML by `tools/maia/convert.py` (re-expressed attention, FP16) |
| chesskit-swift | 0.9.0, https://github.com/chesskit-app/chesskit-swift | MIT (`Licenses/chesskit-swift-MIT.txt`) | Rules, FEN, SAN |
| Lichess puzzle database | https://database.lichess.org/#puzzles | CC0 | Filtered subset in `puzzles.sqlite` (`scripts/build-puzzles.sh`) |
| Lichess chess-openings | https://github.com/lichess-org/chess-openings | CC0 | Opening names |
| Art and sound effects | Generated for this project with Higgsfield (see `ASSETS.md`) | Owned by the project | Pieces, icon, illustrations, sounds |

Citation for Maia-3: Monroe, Eilender, Chalmers, Tang, Anderson. *Chessformer: A Unified
Architecture for Chess Modeling*. ICLR 2026.
