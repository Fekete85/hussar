# ADR-0002 – Maia-3 runs in-process with Core ML

Status: proposed (Stop 1) · 2026-12-10

## Context
Maia-3 (PyTorch, AGPL-3 code and weights) must run offline in a Swift app. Options: Core ML,
ONNX Runtime (fallback per GOAL), or a Python subprocess.

## Decision
**Core ML ML Program, FP16, converted at build time** by `tools/maia/convert.py` (kept in the
repo). Attention and RMSNorm are re-expressed with plain ops and the Elo embedding with float
math, batch fixed to 1. Swift side: `MaiaService` builds the 8-position history tokens
(board mirrored for black, as upstream), applies the legal-move mask, and samples from the
policy (temperature ≈ 1, optional top-p) with a 0.6–2.5 s natural "thinking" delay.
**Default model: Maia3-79M** (best accuracy, 2 ms per move); 5M kept for tests.

## Evidence (M0)
Top-1 agreement with the unmodified upstream PyTorch model on 200 positions × ratings
800/1500/2200: **5M 598/600, 23M 598/600, 79M 598/600 (99.67 %)**. Core ML latency median
0.5 / 0.9 / 2.0 ms. ONNX fallback not needed.

## Consequences
+ No Python, no extra runtime; Neural Engine/GPU; trivially fast.
+ Parity fixture (`fixture-maia3-*.json`, reference top-1 per rating) becomes the D3 test in Swift.
− The AGPL-3 weights are distributed inside the app → see ADR-0006 (licence) at Stop 1.
