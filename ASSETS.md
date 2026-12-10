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

Final art for M6 may replace these; every replacement is recorded here.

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

Credits used so far: **17.75**.
