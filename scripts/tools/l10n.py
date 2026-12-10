#!/usr/bin/env python3
"""Localization tooling.

  l10n.py build  – writes Packages/HussarKit/Sources/L10n/Resources/Localizable.xcstrings from l10n/strings.tsv
  l10n.py check  – fails if a key used in the Swift sources is missing from strings.tsv, or a row lacks Hungarian
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TSV = ROOT / "l10n" / "strings.tsv"
OUT = ROOT / "Packages/HussarKit/Sources/L10n/Resources/Localizable.xcstrings"
SOURCES = ROOT / "Packages/HussarKit/Sources"


def load():
    rows = {}
    for n, line in enumerate(TSV.read_text().splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 2 or not parts[1].strip():
            sys.exit(f"strings.tsv:{n}: expected 'key<TAB>hungarian': {line!r}")
        if parts[0] in rows:
            sys.exit(f"strings.tsv:{n}: duplicate key {parts[0]!r}")
        rows[parts[0]] = parts[1]
    return rows


def used_keys():
    keys = set()
    for f in SOURCES.rglob("*.swift"):
        src = re.sub(r"^\s*///?.*$", "", f.read_text(), flags=re.M)  # ignore comment lines
        # Text("…", bundle: .l10n) / prompt: Text("…", bundle: .l10n) / L10n.string("…"
        for m in re.finditer(r'"((?:[^"\\]|\\.)*)",\s*bundle:\s*\.l10n', src):
            keys.add(m.group(1))
        for m in re.finditer(r'L10n\.(?:string|format)\("((?:[^"\\]|\\.)*)"', src):
            keys.add(m.group(1))
        # string literals returned where a LocalizedStringKey is expected (marked with // l10n)
        for block in re.finditer(r"->\s*LocalizedStringKey\s*\{(.*?)\n    \}", src, re.S):
            keys |= set(re.findall(r'"((?:[^"\\]|\\.)*)"', block.group(1)))
        for block in re.finditer(r"var \w+: LocalizedStringKey\s*\{(.*?)\n    \}", src, re.S):
            keys |= set(re.findall(r'"((?:[^"\\]|\\.)*)"', block.group(1)))
    # interpolation in LocalizedStringKey becomes a format specifier
    # interpolation in a LocalizedStringKey becomes a format specifier; only numbers are
    # interpolated in Text keys (text arguments go through L10n.format with an explicit %@)
    return {re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "%lld", k) for k in keys}


def build():
    rows = load()
    strings = {k: {"localizations": {"en": {"stringUnit": {"state": "translated", "value": k}},
                                       "hu": {"stringUnit": {"state": "translated", "value": v}}}}
               for k, v in sorted(rows.items())}
    OUT.write_text(json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n")
    print(f"wrote {len(rows)} strings to {OUT.relative_to(ROOT)}")


def check():
    rows = load()
    missing = sorted(used_keys() - rows.keys())
    if missing:
        print("missing from l10n/strings.tsv:")
        for k in missing:
            print("  ", k)
        sys.exit(1)
    print(f"l10n OK: {len(used_keys())} keys used, {len(rows)} in strings.tsv, all with Hungarian")


if __name__ == "__main__":
    {"build": build, "check": check}[sys.argv[1]]()
