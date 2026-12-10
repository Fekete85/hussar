# Assets

All original art and sound for Huszár / Hussar is generated with the Higgsfield MCP. Every prompt
starts with the **STYLE (v1)** paragraph of [docs/design/style-guide.md](docs/design/style-guide.md),
word for word, followed by a `SUBJECT:` paragraph (quoted below). Sources are kept unmodified in
`Assets/Source/`. No third-party piece set, chess-site or app branding is copied or imitated.

## In use (Stop 2 choice: pieces A, board A, icon B)

| Asset | Source | Used as | Post-processing |
|---|---|---|---|
| Pieces | `Assets/Source/candidates/pieces-a.svg` | `Packages/HussarKit/Sources/BoardUI/Resources/Pieces/*.svg` | `scripts/tools/split_pieces.py`: 12 groups → one square viewBox each (shared scale and baseline), plus an outline layer (same shapes, one dark colour, thick stroke) so ivory pieces read on ivory squares |
| Board colours | `Assets/Source/candidates/board-a.png` | `Theme.lightSquare` #F4E8D8, `Theme.darkSquare` #94AA8F | colours sampled from the image (average of square centres) |
| App icon | `Assets/Source/candidates/icon-b.png` | `Hussar/Assets.xcassets/AppIcon.appiconset`, `Assets/Source/AppIcon.icns` | `scripts/make-icons.sh` (squircle mask tool copied from MacCommander), `sips` sizes, `iconutil` |

## Illustrations (M6, 2026-12-10)
GPT Image 2.6, quality high, 2k, transparent background; prompt = STYLE (v1) + SUBJECT. Sources in
`Assets/Source/illustrations/`; used as `Packages/HussarKit/Sources/BoardUI/Resources/Art/*.png`
(`sips` resize: coach/empty 512 px, welcome 900 px).

| File | Job | Credits | Used as | SUBJECT |
|---|---|---|---|---|
| `coach.png` | f5aa1d4b | 2 | coach panel avatar, "Where was I?" card | Kind older Hungarian hussar officer, head and shoulders, grey moustache, forest-green dolman with gold braids, small red plume, one finger raised as if explaining |
| `welcome.png` | 17b20eee | 2 | welcome screen | Calm study corner: small chessboard on a wooden table, ivory knight with red plume, tea, window with green hills |
| `empty.png` | 890b1d58 | 2 | empty history | Empty wooden chess box with open lid, one ivory pawn, sprig of leaves |

## Sound effects (M6, 2026-12-10)
Mirelo SFX (`mirelo_text_to_audio`) via Higgsfield. Sources (MP3) in `Assets/Source/sounds/`;
post-processing: `afconvert` to WAV, `scripts/tools/normalize_sound.py` (leading silence trimmed,
peak normalised to 0.6–0.7; piece sounds cut to 0.45 s with a 60 ms fade-out to remove noisy tails),
AAC 96 kbit/s → `Packages/HussarKit/Sources/BoardUI/Resources/Sounds/*.m4a`. Checked numerically
(peak, onset, signal-to-noise) because they cannot be listened to in the build pipeline.

| Sound | Job | Credits | Prompt (abridged) |
|---|---|---|---|
| move (fallback) | 04f3b54e | 0.25 | soft wooden chess piece placed on a felt-covered board |
| capture | bb4b4e30 | 0.25 | a firmer double wooden tap (normalised: raw peak 0.11) |
| check | 088cf999 | 0.25 | a single soft marimba note, calm warning |
| castle | 67b02659 | 0.25 | two wooden pieces placed in quick succession |
| gameend | 3d0b0531 | 0.5 | three soft ascending marimba notes, no silence before (replaced 6c817476, 0.5 cr: sound started at 1.78 s) |
| notify | ccb1e97b | 0.5 | friendly two-note bell chime (replaced 68dc8321, 0.25 cr: nearly silent, peak 0.02) |
| pawn | ed127b7f | 0.25 | one tiny light wooden tap – a pawn's small step |
| knight | 4389146a | 0.25 | a playful little wooden gallop, clip-clop, soft landing |
| bishop | d4893059 | 0.25 | a quick soft diagonal swish ending in a tap |
| rook | 218dd337 | 0.25 | a heavy wooden block sliding across a table, then settling |
| queen | 5b82905a | 0.25 | an elegant soft whoosh with a faint shimmer |
| king | b28bffba | 0.25 | one slow, stately, heavier wooden step |

Piece-specific move sounds were the owner's idea (2026-12-10). Check > castle > capture > piece sound.

## Credits total
Candidates 17.75 + illustrations 6 + sounds 4.25 = **28.0 Higgsfield credits**.

## Visual direction candidates (Stop 2, 2026-12-10)
Source files: `Assets/Source/candidates/`. Prompts: STYLE (v1) + the SUBJECT below.

| File | Model | Settings | Credits | Job id | SUBJECT |
|---|---|---|---|---|---|
| `pieces-a.svg` | GPT Image 2.6 | SVG, quality high, 3:2 | 1.25 | 6ab0846f | Two rows of six (light ivory/charcoal, dark forest green/ivory), classic Staunton, knight with a tiny hussar plume, identical geometry |
| `pieces-b.svg` | Recraft V4.1 | vector, palette of the style guide, 3:2 | 2.5 | bff5c5dc | Same as A on white, "calm horse head with a tiny plume" |
| `pieces-c.png` | GPT Image 2.6 | PNG, transparent, 2k, high | 2 | 914c177e | Light ivory with gold rim, dark charcoal-green; slightly chunky, rounded tops, knight with hussar plume |
| `board-a.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | c6b15b06 | Ivory / sage squares, subtle paper grain, no frame |
| `board-b.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | 158b1b0f | Ivory / forest green linen, gold hairline, narrow green border |
| `board-c.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | 391edfff | Watercolour paper, ivory / muted sage |
| `icon-a.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | 21e42d8c | Ivory knight with brick-red plume and gold clasp on forest green, sage glow, fading checkerboard |
| `icon-b.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | 25685e68 | Forest-green knight head on ivory, mane as gold hussar braids, brick-red dot |
| `icon-c.png` | GPT Image 2.6 | 2k, high, 1:1 | 2 | 0bcc963c | Friendly smiling ivory knight with plume on a 2×2 board corner, gold sun, forest green |

Candidates: **17.75** credits.

## Version 1.1
No new Higgsfield assets: the trays reuse the piece set; arrow and badge colours are code (gold `#C9A24A`, blue `#3E7CB1`, slate `#6B7A8F`). No credits used.
