#!/usr/bin/env python3
"""Split a piece-sheet SVG with groups id="light-king" … "dark-pawn" into 12 square SVGs.

All pieces share one square viewBox (same scale and baseline) so they line up on the board.
Bounding boxes are measured with headless Chrome (getBBox).
Usage: split_pieces.py <sheet.svg> <out-dir>
"""
import json, re, subprocess, sys, tempfile
from pathlib import Path

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
sheet, out = Path(sys.argv[1]), Path(sys.argv[2])
svg = sheet.read_text()
ids = re.findall(r'<g id="((?:light|dark)-(?:king|queen|rook|bishop|knight|pawn))"', svg)
assert len(ids) == 12, ids

html = f"""<html><body>{svg}<pre id="o"></pre><script>
const r = {{}};
for (const id of {json.dumps(ids)}) {{ const b = document.getElementById(id).getBBox(); r[id] = [b.x, b.y, b.width, b.height]; }}
document.getElementById('o').textContent = 'BBOX' + JSON.stringify(r) + 'END';
</script></body></html>"""
with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False) as f:
    f.write(html)
dom = subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--dump-dom", "file://" + f.name],
                     capture_output=True, text=True, timeout=60).stdout
boxes = json.loads(re.search(r"BBOX(.*?)END", dom, re.S).group(1))

top = min(b[1] for b in boxes.values())
bottom = max(b[1] + b[3] for b in boxes.values())
half_w = max(max(abs(b[0]), abs(b[0] + b[2])) for b in boxes.values())
side = max(bottom - top, 2 * half_w) * 1.12  # margin: pieces fill ~89 % of a square
pad_y = (side - (bottom - top)) / 2

OUTLINE = {"w": "#4A4036", "b": "#1E2B24"}  # warm dark brown for ivory, near-black green for dark
STROKE = 5  # outline width in sheet units (piece height ~300)
out.mkdir(parents=True, exist_ok=True)
defs = re.search(r"<defs>.*?</defs>", svg, re.S)
outer_open = re.search(r'<g stroke-linejoin[^>]*>', svg).group(0)
for pid in ids:
    # take the group's inner markup (groups are not nested inside each other)
    m = re.search(rf'<g id="{pid}"[^>]*>(.*?)</g>\s*(?=<g id="|</g>\s*</svg>|</g>\s*$)', svg, re.S)
    body = m.group(1)
    vb = f"{-side/2:.1f} {top - pad_y:.1f} {side:.1f} {side:.1f}"
    # outline: the same shapes in one colour with a thick stroke, drawn behind the piece, so light
    # pieces stay visible on light squares (Core SVG has no reliable filter support)
    colour = OUTLINE["w" if pid.startswith("light") else "b"]
    silhouette = re.sub(r'fill="#[0-9A-Fa-f]{6}"', f'fill="{colour}"', body)
    silhouette = re.sub(r'stroke="#[0-9A-Fa-f]{6}"', f'stroke="{colour}"', silhouette)
    silhouette = re.sub(r'stroke-width="[\d.]+"', lambda m: f'stroke-width="{float(m.group(0).split(chr(34))[1]) + 2 * STROKE}"', silhouette)
    body = f'<g stroke="{colour}" stroke-width="{2 * STROKE}">{silhouette}</g>{body}'
    doc = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}">'
           f'{defs.group(0) if defs else ""}{outer_open}{body}</g></svg>\n')
    name = pid.replace("light", "w").replace("dark", "b")
    (out / f"{name}.svg").write_text(doc)
    print(name, [round(v) for v in boxes[pid]])
print(f"viewBox side {side:.1f}, top {top:.1f}, bottom {bottom:.1f}")
