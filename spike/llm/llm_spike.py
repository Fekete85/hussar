"""Spike: LLM explanations from code-computed chess facts (EN + HU), with a grounding validator.

1. Build 15 realistic beginner mistakes: Maia-3 (800) picks a move, Stockfish measures the drop.
2. Code computes the fact set (eval, best line, simple motifs).
3. The LLM turns the facts into prose; the validator checks every square/move/piece it names.
"""
import json, re, sys, time, urllib.request
from pathlib import Path

import chess, chess.engine, torch

SPIKE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SPIKE / "maia"))
import convert as mc  # reuse model loading and tokenization

VALUE = {chess.PAWN: 1, chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5, chess.QUEEN: 9, chess.KING: 0}
NAME_EN = {chess.PAWN: "pawn", chess.KNIGHT: "knight", chess.BISHOP: "bishop", chess.ROOK: "rook", chess.QUEEN: "queen", chess.KING: "king"}
NAME_HU = {chess.PAWN: "gyalog", chess.KNIGHT: "huszár", chess.BISHOP: "futó", chess.ROOK: "bástya", chess.QUEEN: "vezér", chess.KING: "király"}
HU_LETTER = {"K": "K", "Q": "V", "R": "B", "B": "F", "N": "H"}


def cp(score, pov):
    s = score.pov(pov)
    return s.score(mate_score=10000)


def hanging(board, color):
    """Pieces of `color` attacked by the opponent and not defended, or attacked by a cheaper piece."""
    out = []
    for sq, pc in board.piece_map().items():
        if pc.color != color or pc.piece_type == chess.KING:
            continue
        att = board.attackers(not color, sq)
        if not att:
            continue
        cheapest = min(VALUE[board.piece_at(a).piece_type] for a in att)
        if not board.attackers(color, sq) or cheapest < VALUE[pc.piece_type]:
            out.append({"piece": NAME_EN[pc.piece_type], "square": chess.square_name(sq)})
    return out


def fork_targets(board, move):
    b = board.copy(); b.push(move)
    pc = b.piece_at(move.to_square)
    targets = [s for s in b.attacks(move.to_square)
               if b.piece_at(s) and b.piece_at(s).color != pc.color and VALUE[b.piece_at(s).piece_type] >= 3 or
               (b.piece_at(s) and b.piece_at(s).color != pc.color and b.piece_at(s).piece_type == chess.KING)]
    return [{"piece": NAME_EN[b.piece_at(s).piece_type], "square": chess.square_name(s)} for s in targets] if len(targets) >= 2 else []


def facts_for(board, played, eng):
    me = board.turn
    info_before = eng.analyse(board, chess.engine.Limit(depth=16))
    best = info_before["pv"][0]; best_line = info_before["pv"][:4]
    after = board.copy(); after.push(played)
    info_after = eng.analyse(after, chess.engine.Limit(depth=16))
    reply_line = info_after.get("pv", [])[:3]
    f = {
        "side": "white" if me == chess.WHITE else "black",
        "played": board.san(played),
        "best": board.san(best),
        "eval_before_cp": cp(info_before["score"], me),
        "eval_after_cp": cp(info_after["score"], me),
        "best_line": board.variation_san(best_line),
        "opponent_reply_line": after.variation_san(reply_line) if reply_line else "",
        "hanging_after_played": hanging(after, me),
        "best_move_forks": fork_targets(board, best),
        "best_is_capture": board.is_capture(best),
        "best_captures": NAME_EN[board.piece_at(best.to_square).piece_type] if board.is_capture(best) and board.piece_at(best.to_square) else None,
        "mate_threat_after_played": info_after["score"].pov(not me).is_mate() and info_after["score"].pov(not me).mate() > 0,
    }
    f["drop_cp"] = f["eval_before_cp"] - f["eval_after_cp"]
    # allowed vocabulary for the validator
    sans = {f["played"], f["best"]} | set(re.findall(r"[KQRBN]?[a-h]?[1-8]?x?[a-h][1-8](?:=[QRBN])?[+#]?|O-O(?:-O)?", f["best_line"] + " " + f["opponent_reply_line"]))
    squares = {chess.square_name(s) for s in (played.from_square, played.to_square, best.from_square, best.to_square)}
    for item in f["hanging_after_played"] + f["best_move_forks"]:
        squares.add(item["square"])
    for s in sans:
        squares |= set(re.findall(r"[a-h][1-8]", s))
    pieces = {NAME_EN[p.piece_type] for p in board.piece_map().values()}
    f["_allowed"] = {"moves": sorted(sans), "squares": sorted(squares), "pieces": sorted(pieces)}
    return f


def localize_san(san):
    return re.sub(r"[KQRBN]", lambda m: HU_LETTER[m.group(0)], san) if not san.startswith("O-O") else san


SYSTEM = {
    "en": "You are a warm, patient chess coach for a beginner. You get FACTS computed by a chess engine. "
          "Write 2-3 short sentences in plain English: why the played move was a mistake, and what the better move does. "
          "Use ONLY the moves, squares and pieces named in the FACTS, and only in the roles the FACTS give them. "
          "Do not use numbers or engine scores. Never invent moves, threats or plans. No headings, no lists. "
          "The player (you) plays the you_play colour; say 'your knight' for the player's pieces and 'your opponent's knight' for the others.",
    "hu": "Kedves, türelmes sakkedző vagy egy kezdő mellett. Egy sakkmotor által kiszámolt TÉNYEKET kapsz. "
          "Írj 2-3 rövid, természetes magyar mondatot tegező formában: miért volt hiba a megtett lépés, és mit ér el a jobb lépés. "
          "KIZÁRÓLAG a TÉNYEK-ben megnevezett lépéseket, mezőket és bábukat használd, és csak abban a szerepben, ahogy ott szerepelnek. "
          "Ne írj számokat vagy motor-értékelést. Ne találj ki lépést, fenyegetést vagy tervet. "
          "Szóhasználat: világos és sötét (nem fehér és fekete); király, vezér, bástya, futó, huszár, gyalog; "
          "a lépéseket pontosan úgy írd, ahogy a TÉNYEK-ben vannak. Nincs címsor, nincs felsorolás. "
          "A játékos (te) a you_play színnel játszik; az ellenfél a másik szín. A bábuidat 'a huszárod', az ellenfélét 'az ellenfél huszárja' formában írd. "
          "Ügyelj a helyesírásra és a természetes magyar mondatokra. Stílusminta: "
          "„A Hg5 után a d5-ös futód védtelen maradt, és az ellenfél vezére ingyen leüthette. Jobb lett volna a Fe4, amivel a futó biztonságba kerül, és közben a h7-es gyalogot is támadja.”",
}

VERDICT = {"en": [(300, "blunder"), (100, "mistake"), (0, "inaccuracy")], "hu": [(300, "durva hiba"), (100, "hiba"), (0, "pontatlanság")]}


def semantic(f):
    """Pre-digested facts: roles of every move, piece and square; no raw scores."""
    b = chess.Board(f["fen"]); me = b.turn
    played = b.parse_san(f["played"]); best = b.parse_san(f["best"])
    after = b.copy(); after.push(played)
    reply_tokens = [x for x in (re.sub(r"^\d+\.+", "", t) for t in f["opponent_reply_line"].split()) if x]
    reply = after.parse_san(reply_tokens[0]) if reply_tokens else None
    def pc(board, sq):
        p = board.piece_at(sq); return NAME_EN[p.piece_type] if p else None
    out = {
        "you_play": "white" if me else "black",
        "played_move": {"san": f["played"], "piece": pc(b, played.from_square), "from": chess.square_name(played.from_square), "to": chess.square_name(played.to_square)},
        "severity": next(w for lim, w in VERDICT["en"] if f["drop_cp"] >= lim),
        "better_move": {"san": f["best"], "piece": pc(b, best.from_square), "from": chess.square_name(best.from_square), "to": chess.square_name(best.to_square),
                         "captures": pc(b, best.to_square) if b.is_capture(best) else None, "gives_check": b.gives_check(best)},
        "pieces_left_hanging_by_played_move": f["hanging_after_played"],
        "better_move_attacks_two_pieces": f["best_move_forks"],
    }
    if reply:
        out["opponent_best_reply"] = {"san": after.san(reply), "piece": pc(after, reply.from_square), "to": chess.square_name(reply.to_square),
                                      "captures": pc(after, reply.to_square) if after.is_capture(reply) else None, "gives_check": after.gives_check(reply)}
    if f["mate_threat_after_played"]:
        out["opponent_can_force_mate"] = True
    # validator vocabulary: squares and (piece, square) pairs that the text may use
    boards = [b, after]
    bb = b.copy(); bb.push(best); boards.append(bb)
    if reply:
        ar = after.copy(); ar.push(reply); boards.append(ar)
    squares = {out["played_move"]["from"], out["played_move"]["to"], out["better_move"]["from"], out["better_move"]["to"]}
    squares |= {i["square"] for i in f["hanging_after_played"] + f["best_move_forks"]}
    if reply:
        squares |= {chess.square_name(reply.from_square), out["opponent_best_reply"]["to"]}
    pairs = {(NAME_EN[x.piece_type], chess.square_name(sq)) for bd in boards for sq, x in bd.piece_map().items() if chess.square_name(sq) in squares}
    moves = {out["played_move"]["san"], out["better_move"]["san"]} | ({out["opponent_best_reply"]["san"]} if reply else set())
    out["_v"] = {"squares": sorted(squares), "pairs": sorted(pairs), "moves": sorted(moves)}
    return out


def localize(obj, lang):
    if lang == "en":
        return obj
    tr = {**{v: NAME_HU[k] for k, v in NAME_EN.items()}, "white": "világos", "black": "sötét",
          "blunder": "durva hiba", "mistake": "hiba", "inaccuracy": "pontatlanság"}
    if isinstance(obj, dict):
        return {k: (localize_san(v) if k == "san" else localize(v, lang)) for k, v in obj.items()}
    if isinstance(obj, list):
        return [localize(x, lang) for x in obj]
    return tr.get(obj, obj) if isinstance(obj, str) else obj


def prompt_facts(f, lang):
    sem = {k: v for k, v in semantic(f).items() if not k.startswith("_")}
    return json.dumps(localize(sem, lang), ensure_ascii=False)


def llm(model, lang, f, url="http://localhost:1234/v1/chat/completions"):
    body = {"model": model, "temperature": 0.3, "max_tokens": 400, "ttl": 600, "reasoning_effort": "none",
            "messages": [{"role": "system", "content": SYSTEM[lang]},
                         {"role": "user", "content": "FACTS: " + prompt_facts(f, lang)}]}
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json"})
    t = time.time()
    with urllib.request.urlopen(req, timeout=300) as r:
        d = json.load(r)
    text = d["choices"][0]["message"]["content"]
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S).strip()
    return text, time.time() - t, d.get("usage", {})


PIECE_RE = {"en": {"pawn": "pawn", "knight": "knight", "bishop": "bishop", "rook": "rook", "queen": "queen", "king": "king"},
            "hu": {"gyalog": "pawn", "huszár": "knight", "futó": "bishop", "bástyá": "rook", "bástya": "rook", "vezér": "queen", "király": "king"}}


def validate(text, f, lang):
    """Grounding check: squares, moves, piece-on-square claims and numbers must come from the facts."""
    v = semantic(f)["_v"]
    errs = [] if len(text.split()) >= 8 else ["empty or too short"]
    sqs = set(re.findall(r"\b([a-h][1-8])", text))
    errs += [f"square {s}" for s in sqs if s not in v["squares"]]
    letters = "KQRBN" if lang == "en" else "KVBFH"
    allowed = {localize_san(m).rstrip("+#") if lang == "hu" else m.rstrip("+#") for m in v["moves"]}
    for mv in set(re.findall(rf"(?<![\w])([{letters}][a-h]?[1-8]?x?[a-h][1-8](?:=[{letters}])?|[a-h]x[a-h][1-8](?:=[{letters}])?|O-O(?:-O)?)", text)):
        if mv not in allowed:
            errs.append(f"move {mv}")
    # explicit piece-on-square claims must match a fact board ("knight on c6", "c6-os huszár", "huszár a c6-on")
    pairs = {tuple(p) for p in v["pairs"]}
    sem = semantic(f)
    moves_to = {(sem[k]["piece"], sem[k]["to"]) for k in ("played_move", "better_move")}
    stems = "|".join(PIECE_RE[lang])
    pats = [rf"\b({stems})\w*\s+(?:on|to|from|at|in)\s+([a-h][1-8])"] if lang == "en" else \
           [rf"\b([a-h][1-8])-?\w*\s+(?:mezőn\s+(?:álló\s+)?|mezőre\s+)?({stems})", rf"\b({stems})\w*\s+(?:a|az)\s+([a-h][1-8])"]
    for pat in pats:
        for m in re.finditer(pat, text.lower()):
            a, b2 = m.groups()
            stem, sq = (a, b2) if not re.fullmatch(r"[a-h][1-8]", a) else (b2, a)
            piece = PIECE_RE[lang][stem]
            if (piece, sq) not in pairs and (piece, sq) not in moves_to:
                errs.append(f"{piece} on {sq}")
    stripped = re.sub(r"[a-hKQRBNVHFO][\w=+#-]*[1-8]", "", text)
    if re.search(r"\d", stripped):
        errs.append("number")
    if lang == "hu" and re.search(r"\b(fehér|fekete)", text.lower()):
        errs.append("term fehér/fekete")
    return sorted(set(errs))


def build_positions(n=15):
    model, cfg = mc.load("maia3-79m", SPIKE / "models" / "maia3-79m.pt")
    fixture = json.loads((SPIKE / "maia" / "fixture-maia3-5m.json").read_text())["positions"]
    eng = chess.engine.SimpleEngine.popen_uci(str(SPIKE / "bin" / "stockfish"))
    torch.manual_seed(3)
    cands = []
    for pos in fixture[:120]:
        b = chess.Board(); hist = [b.copy()]
        for u in pos["moves"]:
            b.push(chess.Move.from_uci(u)); hist.append(b.copy())
        t = mc.tokens_for(hist, cfg.history).unsqueeze(0)
        with torch.no_grad():
            lg = model(t, torch.tensor([800]), torch.tensor([800]))[0][0]
        mask = mc.get_legal_moves_mask(b, mc.IDX)
        p = torch.softmax(lg.masked_fill(~mask, float("-inf")), -1)
        u = mc.ALL[int(torch.multinomial(p, 1))]
        u = mc.mirror_move(u) if b.turn == chess.BLACK else u
        mv = chess.Move.from_uci(u)
        before = cp(eng.analyse(b, chess.engine.Limit(depth=12))["score"], b.turn)
        a = b.copy(); a.push(mv)
        after = cp(eng.analyse(a, chess.engine.Limit(depth=12))["score"], b.turn)
        if before - after >= 150 and abs(before) < 600:
            cands.append((before - after, b.fen(), mv.uci()))
    cands.sort(reverse=True)
    picked = cands[:n]
    facts = []
    for _, fen, u in picked:
        b = chess.Board(fen)
        facts.append({"fen": fen, **facts_for(b, chess.Move.from_uci(u), eng)})
    eng.quit()
    return facts


def main():
    model = sys.argv[1] if len(sys.argv) > 1 else "qwen/qwen3.6-35b-a3b"
    fx = SPIKE / "llm" / "facts.json"
    if not fx.exists():
        fx.write_text(json.dumps(build_positions(), ensure_ascii=False, indent=1))
    facts = json.loads(fx.read_text())
    results = []; lat = []; passed = {"en": 0, "hu": 0}
    for i, f in enumerate(facts):
        for lang in ("en", "hu"):
            text, dt, usage = llm(model, lang, f)
            errs = validate(text, f, lang)
            retried = False
            if errs:  # retry once, as the app will
                text2, dt2, _ = llm(model, lang, f); errs2 = validate(text2, f, lang); retried = True
                if not errs2:
                    text, errs = text2, errs2
                dt += dt2
            lat.append(dt); passed[lang] += not errs
            results.append({"i": i, "lang": lang, "fen": f["fen"], "played": f["played"], "best": f["best"],
                            "drop_cp": f["drop_cp"], "text": text, "errors": errs, "retried": retried, "seconds": round(dt, 2)})
            print(f"[{i:2}] {lang} {'PASS' if not errs else 'FAIL '+str(errs)}{' (retry)' if retried else ''} {dt:.1f}s :: {text}")
    out = SPIKE / "llm" / f"results-{model.replace('/', '_')}.json"
    out.write_text(json.dumps(results, ensure_ascii=False, indent=1))
    lat.sort()
    print(f"MODEL {model}: validator pass EN {passed['en']}/{len(facts)}, HU {passed['hu']}/{len(facts)}; "
          f"latency median {lat[len(lat)//2]:.1f}s, max {lat[-1]:.1f}s")


if __name__ == "__main__":
    main()
