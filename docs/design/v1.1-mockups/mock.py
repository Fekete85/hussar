#!/usr/bin/env python3
"""Renders the 1.1 design mock-ups (hint card with alternatives, captured-pieces trays) as HTML.
Usage: python3 mock.py  -> hint-en.html, hint-hu.html, trays-en.html, trays-hu.html (then screenshot)."""
import base64, pathlib

HERE = pathlib.Path(__file__).parent
PIECES = HERE.parents[2] / "Packages/HussarKit/Sources/BoardUI/Resources/Pieces"
NAMES = {"k": "king", "q": "queen", "r": "rook", "b": "bishop", "n": "knight", "p": "pawn"}
SQ = 64


def img(code, size):
    color = "w" if code.isupper() else "b"
    data = base64.b64encode((PIECES / f"{color}-{NAMES[code.lower()]}.svg").read_bytes()).decode()
    return f'<img src="data:image/svg+xml;base64,{data}" width="{size}" height="{size}">'


def board(fen, arrows=(), last=()):
    rows = fen.split()[0].split("/")
    cells = []
    for r, row in enumerate(rows):
        f = 0
        for ch in row:
            if ch.isdigit():
                for _ in range(int(ch)):
                    cells.append((r, f, None)); f += 1
            else:
                cells.append((r, f, ch)); f += 1
    html = [f'<div class="board" style="width:{SQ*8}px;height:{SQ*8}px">']
    for r, f, p in cells:
        sq = "abcdefgh"[f] + str(8 - r)
        dark = (r + f) % 2 == 1
        bg = "#94AA8F" if dark else "#F4E8D8"
        if sq in last:
            bg = "#D9C27A" if not dark else "#B7A95F"
        html.append(f'<div class="sq" style="left:{f*SQ}px;top:{r*SQ}px;background:{bg}">{img(p, SQ) if p else ""}</div>')
    svg = [f'<svg class="arrows" width="{SQ*8}" height="{SQ*8}">']
    for i, (a, b, col) in enumerate(arrows):
        x1, y1 = ("abcdefgh".index(a[0]) + .5) * SQ, (8 - int(a[1]) + .5) * SQ
        x2, y2 = ("abcdefgh".index(b[0]) + .5) * SQ, (8 - int(b[1]) + .5) * SQ
        svg.append(f'<defs><marker id="h{i}" markerWidth="4" markerHeight="4" refX="2.2" refY="2" orient="auto">'
                   f'<path d="M0,0 L4,2 L0,4 z" fill="{col}"/></marker></defs>'
                   f'<line x1="{x1}" y1="{y1}" x2="{x2 - (x2-x1)*0.22}" y2="{y2 - (y2-y1)*0.22}" stroke="{col}" '
                   f'stroke-width="{SQ*0.16}" stroke-linecap="round" marker-end="url(#h{i})" opacity="0.9"/>'
                   f'<circle cx="{x1}" cy="{y1}" r="12" fill="{col}"/><text x="{x1}" y="{y1+5}" text-anchor="middle" '
                   f'font-size="14" font-weight="700" fill="white">{i+1}</text>')
    svg.append("</svg>")
    html += svg + ["</div>"]
    return "".join(html)


def tray(pieces, plus):
    out = '<div class="tray">' + "".join(f'<span class="tp">{img(p, 28)}</span>' for p in pieces)
    if plus:
        out += f'<span class="plus">{plus}</span>'
    return out + "</div>"


CSS = """
body{margin:0;font:14px -apple-system,'SF Pro Text',sans-serif;background:#ECEAE4;color:#222}
.win{display:flex;gap:20px;padding:24px;background:#F7F5F0;width:max-content}
.frame{background:#2F4A3A;padding:4px;border-radius:6px;box-shadow:0 6px 12px rgba(0,0,0,.15)}
.board{position:relative}.sq{position:absolute;width:64px;height:64px}.arrows{position:absolute;left:0;top:0}
.side{width:300px;display:flex;flex-direction:column;gap:10px}
h2{margin:0;font-size:19px}.muted{color:#777}
.card{background:rgba(201,162,74,.14);border-radius:10px;padding:12px}
.cand{display:flex;gap:8px;align-items:flex-start;margin:6px 0}
.badge{width:20px;height:20px;border-radius:10px;color:#fff;font-weight:700;font-size:12px;display:flex;align-items:center;justify-content:center;flex:none}
.mv{font-weight:600}.rank{font-size:12px;padding:1px 6px;border-radius:6px;background:rgba(0,0,0,.07);margin-left:4px}
.plan{border-top:1px solid rgba(0,0,0,.1);margin-top:8px;padding-top:8px}
.note{font-style:italic;color:#666;margin-top:6px}
.btns{display:flex;gap:8px}.btn{border:1px solid #ccc;border-radius:6px;padding:3px 10px;background:#fff}
.btn.p{background:#2F4A3A;color:#fff;border-color:#2F4A3A}
.tray{height:34px;display:flex;align-items:center;padding:0 4px}.tp{margin-right:-8px}.plus{margin-left:16px;font-weight:700;color:#2F4A3A}
.endcard{background:#fff;border-radius:18px;padding:22px;box-shadow:0 8px 20px rgba(0,0,0,.2);text-align:center;width:330px}
.label{font-size:11px;color:#999;text-transform:uppercase;letter-spacing:.05em}
"""

T = {
    "en": dict(learn="Learn", tomove="White to move", hint="Hint", plan="Plan", tb="Take back", flip="Flip board",
               t1="There is one move that improves your position.", t2="Look at your pawn on c2.",
               c=[("c3", "best", "prepares d4 to take over the centre"),
                  ("O-O", "also good", "brings your king to safety and the rook towards the centre"),
                  ("d3", "playable but slower", "protects your pawn on e4 and opens the way for your bishop on c1")],
               plantitle="Plan",
               plantext="A likely plan: c3 and then d4 to take the centre; after that castle with O-O so your king is safe.",
               note="Your plan: “attack f7 with the knight”",
               whymine="Why my move?", whytheirs="Why that move?",
               end="You won!", endsub="Every game teaches something. Review it when you are ready.",
               new="New game", swap="Swap colours", review="Review the game", close="Close",
               maia="Maia 1100", you="You"),
    "hu": dict(learn="Tanulás", tomove="Világos lép", hint="Tipp", plan="Terv", tb="Visszalépés", flip="Tábla forgatása",
               t1="Van egy lépés, amivel javíthatsz az állásodon.", t2="Nézd meg a c2-es gyalogodat.",
               c=[("c3", "legjobb", "előkészíti a d4-et, hogy átvedd a centrumot"),
                  ("O-O", "ez is jó", "biztonságba viszi a királyodat, a bástyád a centrum felé indul"),
                  ("d3", "játszható, de lassabb", "védi az e4-es gyalogodat, és utat nyit a c1-es futódnak")],
               plantitle="Terv",
               plantext="Valószínű terv: c3, majd d4, hogy tiéd legyen a centrum; utána sáncolj (O-O), hogy a királyod biztonságban legyen.",
               note="A te terved: „támadni az f7-et a huszárral”",
               whymine="Miért a lépésem?", whytheirs="Miért ez a lépés?",
               end="Nyertél!", endsub="Minden játszmából lehet tanulni. Nézd át, amikor készen állsz.",
               new="Új játszma", swap="Színcsere", review="Játszma átnézése", close="Bezárás",
               maia="Maia 1100", you="Te"),
}
COLS = ["#C9A24A", "#3E7CB1", "#6B7A8F"]


def hint_page(l):
    t = T[l]
    fen = "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4"
    b = board(fen, arrows=[("c2", "c3", COLS[0]), ("e1", "g1", COLS[1]), ("d2", "d3", COLS[2])], last=("f8", "c5"))
    cands = "".join(
        f'<div class="cand"><div class="badge" style="background:{COLS[i]}">{i+1}</div><div><span class="mv">{m}</span>'
        f'<span class="rank">{r}</span><br><span class="muted">{w}</span></div></div>' for i, (m, r, w) in enumerate(t["c"]))
    side = (f'<h2>{t["learn"]}</h2><div class="muted">{t["tomove"]}</div><div><b>{t["maia"]}</b></div>'
            f'<div class="card">💡 {t["t1"]}<br>{t["t2"]}{cands}<div class="plan"><b>{t["plantitle"]}</b><br>{t["plantext"]}'
            f'<div class="note">{t["note"]}</div></div></div>'
            f'<div class="btns"><span class="btn">💡 {t["hint"]}</span><span class="btn">🧭 {t["plan"]}</span>'
            f'<span class="btn">↶ {t["tb"]}</span></div>'
            f'<div class="btns"><span class="btn">{t["whymine"]}</span><span class="btn">{t["whytheirs"]}</span></div>')
    return f'<div class="win"><div class="frame">{b}</div><div class="side">{side}</div></div>'


def trays_page(l):
    t = T[l]
    # White (the owner) has taken a bishop, two knights and a pawn; Black a knight and a pawn
    fen = "r1bqk2r/ppp2ppp/8/3p4/3P4/2PB1N2/PP3PPP/R1BQK2R b KQkq - 0 9"
    b = board(fen, last=("e4", "d3"))
    top = tray(["N", "P"], "")            # what Black (top) captured
    bottom = tray(["b", "n", "n", "p"], "+6")  # what White (bottom, the owner) captured
    left = (f'<div><div class="label">{t["maia"]}</div>{top}<div class="frame">{b}</div>{bottom}<div class="label">{t["you"]}</div></div>')
    end = (f'<div class="endcard"><div style="font-size:34px">👑</div><h2>{t["end"]}</h2><p class="muted">{t["endsub"]}</p>'
           f'<div class="btns" style="justify-content:center;flex-wrap:wrap"><span class="btn p">{t["new"]}</span>'
           f'<span class="btn">{t["swap"]}</span><span class="btn">{t["review"]}</span><span class="btn">{t["close"]}</span></div></div>')
    return f'<div class="win">{left}<div class="side" style="justify-content:center">{end}</div></div>'


for l in ("en", "hu"):
    for name, fn in (("hint", hint_page), ("trays", trays_page)):
        (HERE / f"{name}-{l}.html").write_text(f'<!DOCTYPE html><html><head><meta charset="utf-8"><style>{CSS}</style></head><body>{fn(l)}</body></html>')
