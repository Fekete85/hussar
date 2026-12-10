#!/bin/bash
# Builds the third-party engines into Models/ (git-ignored), reproducibly from pinned sources:
#   Models/stockfish            Stockfish 19 universal binary (GPL-3.0)
#   Models/Maia3.mlmodelc       Maia-3 79M, Core ML FP16, compiled (AGPL-3.0 weights)
# Requires: Xcode, uv (Python env for the one-off conversion), git, curl.
#   scripts/fetch-models.sh [--force]
set -euo pipefail
cd "$(dirname "$0")/.."
SF_TAG=sf_19
MAIA_COMMIT=1e13597c42d4858b7cfd7cfdae01e297263364b2
MAIA_MODEL=maia3-79m
OUT=Models; WORK=build/models
mkdir -p "$OUT" "$WORK"
force=${1:-}

if [ ! -x "$OUT/stockfish" ] || [ "$force" = --force ]; then
    echo "== Stockfish $SF_TAG"
    rm -rf "$WORK/stockfish"
    git clone -q --depth 1 --branch "$SF_TAG" https://github.com/official-stockfish/Stockfish.git "$WORK/stockfish"
    make -C "$WORK/stockfish/src" -j"$(sysctl -n hw.ncpu)" macos-lipo COMP=clang >"$WORK/stockfish-build.log" 2>&1
    cp "$WORK/stockfish/src/stockfish" "$OUT/stockfish"
fi
lipo -archs "$OUT/stockfish"

if [ ! -d "$OUT/Maia3.mlmodelc" ] || [ "$force" = --force ]; then
    echo "== Maia-3 ($MAIA_MODEL)"
    [ -d "$WORK/maia3" ] || git clone -q https://github.com/CSSLab/maia3.git "$WORK/maia3"
    git -C "$WORK/maia3" checkout -q "$MAIA_COMMIT"
    [ -d "$WORK/venv" ] || uv venv -q -p 3.12 "$WORK/venv"
    uv pip install -q -p "$WORK/venv" "torch==2.7.0" "coremltools==9.0" python-chess numpy huggingface-hub
    "$WORK/venv/bin/python" -W ignore tools/maia/convert.py --model "$MAIA_MODEL" --precision fp16 \
        --maia-src "$WORK/maia3" --models-dir "$WORK" --fixture tools/maia/fixture-$MAIA_MODEL.json
    rm -rf "$OUT/Maia3.mlmodelc"
    xcrun coremlcompiler compile "$WORK/$MAIA_MODEL-fp16.mlpackage" "$WORK/compiled" >/dev/null
    mv "$WORK/compiled/$MAIA_MODEL-fp16.mlmodelc" "$OUT/Maia3.mlmodelc"
fi
du -sh "$OUT"/*
