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
        if len(parts) not in (2, 3) or not parts[1].strip():
            sys.exit(f"strings.tsv:{n}: expected 'key<TAB>hungarian[<TAB>english]': {line!r}")
        if parts[0] in rows:
            sys.exit(f"strings.tsv:{n}: duplicate key {parts[0]!r}")
        # identifier keys (theme.fork, drill.kq-k) carry their English text in a third column
        rows[parts[0]] = (parts[1], parts[2] if len(parts) == 3 else parts[0])
    return rows


def used_keys():
    keys = set()
    for f in SOURCES.rglob("*.swift"):
        src = re.sub(r"^\s*///?.*$", "", f.read_text(), flags=re.M)  # ignore comment lines
        # Text("…", bundle: .l10n) / prompt: Text("…", bundle: .l10n) / L10n.string("…"
        for m in re.finditer(r'"((?:[^"\\]|\\.)*)",\s*bundle:\s*\.l10n', src):
            keys.add(m.group(1))
        # both branches of a ternary inside Text(cond ? "A" : "B", bundle: .l10n)
        for m in re.finditer(r'\?\s*"((?:[^"\\]|\\.)*)"\s*:\s*"((?:[^"\\]|\\.)*)",\s*bundle:\s*\.l10n', src):
            keys.add(m.group(1)); keys.add(m.group(2))
        for m in re.finditer(r'(?:L10n\.(?:string|format)|\bL)\("((?:[^"\\]|\\.)*)"', src):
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
    strings = {k: {"localizations": {"en": {"stringUnit": {"state": "translated", "value": en}},
                                       "hu": {"stringUnit": {"state": "translated", "value": hu}}}}
               for k, (hu, en) in sorted(rows.items())}
    OUT.write_text(json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n")
    print(f"wrote {len(rows)} strings to {OUT.relative_to(ROOT)}")


DYNAMIC = {"theme.": "PuzzleThemes.all", "drill.": "EndgameDrill.all"}


def check():
    rows = load()
    # keys built at run time from a list must all be present
    src = "\n".join(f.read_text() for f in SOURCES.rglob("*.swift"))
    themes = re.search(r"static let all = \[(.*?)\]", src[src.index("enum PuzzleThemes"):], re.S).group(1)
    dynamic = {"theme." + t for t in re.findall(r'"(\w+)"', themes)}
    dynamic |= {"drill." + d for d in re.findall(r'EndgameDrill\(id: "([\w-]+)"', src)}
    missing = sorted((used_keys() | dynamic) - rows.keys())
    if missing:
        print("missing from l10n/strings.tsv:")
        for k in missing:
            print("  ", k)
        sys.exit(1)
    print(f"l10n OK: {len(used_keys())} keys used, {len(rows)} in strings.tsv, all with Hungarian")


if __name__ == "__main__":
    {"build": build, "check": check}[sys.argv[1]]()
