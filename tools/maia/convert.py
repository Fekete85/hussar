"""Spike: convert a Maia-3 checkpoint to Core ML and check top-1 parity with PyTorch."""
import argparse, json, math, random, sys, time
from collections import deque
from pathlib import Path
from types import SimpleNamespace

import chess, numpy as np, torch, coremltools as ct

def _maia_src():
    # --maia-src <dir> (scripts/fetch-models.sh) or the spike checkout
    if "--maia-src" in sys.argv:
        return sys.argv[sys.argv.index("--maia-src") + 1]
    return str(Path(__file__).resolve().parents[2] / "spike" / "vendor" / "maia3")


sys.path.insert(0, _maia_src())
from maia3.models import MAIA3Model
from maia3.model_registry import MODEL_SPECS
from maia3.dataset import tokenize_board, get_legal_moves_mask
from maia3.utils import get_all_possible_moves, mirror_move

ALL = get_all_possible_moves(); IDX = {m: i for i, m in enumerate(ALL)}


def cfg_for(name):
    spec = next(s for s in MODEL_SPECS if s.name == name)
    return SimpleNamespace(**spec.config)


def load(name, ckpt):
    cfg = cfg_for(name)
    m = MAIA3Model(cfg)
    sd = torch.load(ckpt, map_location="cpu", weights_only=True)
    sd = sd.get("model_state_dict", sd)
    m.load_state_dict({k.replace("smolgen", "gab"): v for k, v in sd.items()}, strict=True)
    return m.eval(), cfg


def _mha_forward(self, query, key=None, value=None, need_weights=False, attn_mask=None, **kw):
    """Explicit attention with the same weights as nn.MultiheadAttention (traces cleanly)."""
    x = query; B, T, D = 1, 64, self.mha.embed_dim; H = self.num_heads; hd = D // H
    mha = self.mha
    qkv = torch.nn.functional.linear(x, mha.in_proj_weight, mha.in_proj_bias)
    q, k, v = qkv.chunk(3, dim=-1)
    q = q.reshape(B, T, H, hd).transpose(1, 2); k = k.reshape(B, T, H, hd).transpose(1, 2); v = v.reshape(B, T, H, hd).transpose(1, 2)
    att = (q @ k.transpose(-1, -2)) / math.sqrt(hd)
    if self.use_gab:
        att = att + _sq_bias_b1(self, x)
    o = torch.softmax(att, dim=-1) @ v
    o = o.transpose(1, 2).reshape(B, T, D)
    return torch.nn.functional.linear(o, mha.out_proj.weight, mha.out_proj.bias), None


def _sq_bias_b1(self, squares):
    """Same as MHA._sq_bias with the batch fixed to 1 (static shapes for Core ML)."""
    if self.sm1 is not None:
        y = self.sm1(squares).reshape(1, -1)
    else:
        y = torch.mean(squares, dim=1)
    y = self.ln1(self.sm_act(self.sm2(y)))
    y = self.ln2(self.sm_act(self.sm3(y))).reshape(1, self.num_heads, self.gen_size)
    return torch.einsum("bhi,oi->bho", y, self.gab_weight).reshape(1, self.num_heads, 64, 64)


def _rms_forward(self, x):
    eps = self.eps if self.eps is not None else torch.finfo(x.dtype).eps
    return x * torch.rsqrt(x.pow(2).mean(-1, keepdim=True) + eps) * self.weight


class Export(torch.nn.Module):
    """tokens (1,64,12*H) float, elos (1,2) float [self, oppo] -> move logits (1,4352)."""
    def __init__(self, m):
        super().__init__(); self.m = m
        lo = m.elo_embedding_low.weight[0].detach(); hi = m.elo_embedding_high.weight[0].detach()
        self.register_buffer("lo", lo); self.register_buffer("hi", hi)
        # replace the embedding lookup with plain float math (same formula as interpolate_elo)
        def interp(elos):
            w = torch.clamp(elos.float(), 0, 5000) / 5000
            return w.unsqueeze(1) * self.lo + (1 - w).unsqueeze(1) * self.hi
        m.interpolate_elo = interp
        import maia3.models as mm, types
        for mod in m.modules():
            if isinstance(mod, mm.MHA):
                mod.forward = types.MethodType(_mha_forward, mod)
            if isinstance(mod, torch.nn.RMSNorm):
                mod.forward = types.MethodType(_rms_forward, mod)
    def forward(self, tokens, elos):
        return self.m(tokens, elos[:, 0], elos[:, 1])[0]


def tokens_for(history_boards, H):
    toks = [tokenize_board(b) for b in history_boards[-H:]]
    if len(toks) < H:
        toks = [toks[0]] * (H - len(toks)) + toks
    return torch.cat(toks, dim=1)  # (64, 12H); time info excluded by include_time_info=False


def top1(logits, board):
    mask = get_legal_moves_mask(board, IDX)
    l = torch.as_tensor(logits).float().masked_fill(~mask, float("-inf"))
    u = ALL[int(torch.argmax(l))]
    return mirror_move(u) if board.turn == chess.BLACK else u


def make_positions(model, cfg, n, seed):
    """Human-like positions: Maia self-play with sampling at mixed ratings, 1 position per few plies."""
    rng = random.Random(seed); torch.manual_seed(seed)
    out = []
    while len(out) < n:
        elo = rng.choice([800, 1200, 1600, 2000])
        b = chess.Board(); hist = [b.copy()]
        take = set(rng.sample(range(6, 70), 4))
        for ply in range(80):
            if b.is_game_over(): break
            t = tokens_for(hist, cfg.history).unsqueeze(0)
            with torch.no_grad():
                lg = model(t, torch.tensor([elo]), torch.tensor([elo]))[0][0]
            mask = get_legal_moves_mask(b, IDX)
            p = torch.softmax(lg.masked_fill(~mask, float("-inf")), -1)
            u = ALL[int(torch.multinomial(p, 1))]
            u = mirror_move(u) if b.turn == chess.BLACK else u
            b.push(chess.Move.from_uci(u)); hist.append(b.copy())
            if ply in take and not b.is_game_over():
                out.append({"start": chess.STARTING_FEN, "moves": [m.uci() for m in b.move_stack]})
                if len(out) >= n: break
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="maia3-23m")
    ap.add_argument("--n", type=int, default=200)
    ap.add_argument("--precision", default="fp16", choices=["fp16", "fp32"])
    ap.add_argument("--fixture", default=str(Path(__file__).parent / "fixture.json"))
    ap.add_argument("--maia-src", default=None)
    ap.add_argument("--models-dir", default=str(Path(__file__).resolve().parents[2] / "spike" / "models"))
    a = ap.parse_args()
    root = Path(a.models_dir)
    ckpt = root / f"{a.model}.pt"
    if not ckpt.exists():
        from huggingface_hub import hf_hub_download
        spec = next(s for s in MODEL_SPECS if s.name == a.model)
        ckpt = Path(hf_hub_download(spec.repo_id, spec.checkpoint_filename, local_dir=str(root)))
    model, cfg = load(a.model, ckpt)
    print(f"model {a.model}: {sum(p.numel() for p in model.parameters())/1e6:.1f} M params, history {cfg.history}")

    fx = Path(a.fixture)
    if fx.exists():
        positions = json.loads(fx.read_text())["positions"]
    else:
        positions = make_positions(model, cfg, a.n, seed=7)
        fx.write_text(json.dumps({"positions": positions}, indent=0))
    print(f"positions: {len(positions)}")

    ref_model, _ = load(a.model, ckpt)  # pristine upstream code, never patched
    exp = Export(model).eval()
    ex_t = torch.zeros(1, 64, 12 * cfg.history); ex_e = torch.tensor([[1500.0, 1500.0]])
    with torch.no_grad():
        traced = torch.jit.trace(exp, (ex_t, ex_e))
    t0 = time.time()
    ml = ct.convert(traced, inputs=[ct.TensorType("tokens", shape=ex_t.shape), ct.TensorType("elos", shape=ex_e.shape)],
                    outputs=[ct.TensorType("logits")], convert_to="mlprogram",
                    minimum_deployment_target=ct.target.macOS15,
                    compute_precision=ct.precision.FLOAT16 if a.precision == "fp16" else ct.precision.FLOAT32)
    out = root / f"{a.model}-{a.precision}.mlpackage"
    ml.save(str(out)); print(f"converted in {time.time()-t0:.0f} s -> {out.name}")
    ml = ct.models.MLModel(str(out), compute_units=ct.ComputeUnit.ALL)

    ratings = [800, 1500, 2200]; agree = 0; total = 0; lat = []; per = {}
    ref = {}
    for i, pos in enumerate(positions):
        b = chess.Board(pos["start"]); hist = [b.copy()]
        for u in pos["moves"]:
            b.push(chess.Move.from_uci(u)); hist.append(b.copy())
        t = tokens_for(hist, cfg.history).unsqueeze(0)
        for r in ratings:
            e = torch.tensor([[float(r), float(r)]])
            with torch.no_grad():
                pt = top1(ref_model(t, torch.tensor([r]), torch.tensor([r]))[0][0], b)
            s = time.perf_counter(); cm = ml.predict({"tokens": t.numpy(), "elos": e.numpy()})["logits"][0]; lat.append(time.perf_counter() - s)
            c = top1(cm, b)
            ok = pt == c; agree += ok; total += 1; per.setdefault(r, [0, 0]); per[r][0] += ok; per[r][1] += 1
            ref.setdefault(str(i), {})[str(r)] = pt
    for p, i in zip(positions, range(len(positions))):
        p["reference_top1"] = ref[str(i)]
    fx.write_text(json.dumps({"model": a.model, "ratings": ratings, "positions": positions}, indent=0))
    print("per rating:", {r: f"{v[0]}/{v[1]}" for r, v in per.items()})
    print(f"TOP-1 AGREEMENT {a.model} {a.precision}: {agree}/{total} = {100*agree/total:.2f} %")
    lat = sorted(lat); print(f"Core ML latency: median {1000*lat[len(lat)//2]:.1f} ms, p95 {1000*lat[int(len(lat)*.95)]:.1f} ms")


if __name__ == "__main__":
    main()
