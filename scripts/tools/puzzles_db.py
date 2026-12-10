#!/usr/bin/env python3
"""Reads the Lichess puzzle CSV on stdin and writes the filtered SQLite database.

Selection (Stop 1: rating ≤ 2000, popular, all themes): popularity ≥ 90 and ≥ 1000 plays, then the
25 000 most-played puzzles per 100-point rating band (≈ 400 k puzzles, balanced across levels).

CSV columns: PuzzleId,FEN,Moves,Rating,RatingDeviation,Popularity,NbPlays,Themes,GameUrl,OpeningTags
In Lichess puzzles the FEN is the position BEFORE the opponent's move; Moves[0] is that move,
then the solver's moves alternate with the replies.
"""
import csv, sqlite3, sys
from pathlib import Path

out, openings_dir = sys.argv[1], Path(sys.argv[2])
db = sqlite3.connect(out)
db.executescript("""
CREATE TABLE puzzle (id TEXT PRIMARY KEY, fen TEXT NOT NULL, moves TEXT NOT NULL, rating INTEGER NOT NULL,
                     popularity INTEGER NOT NULL, plays INTEGER NOT NULL, themes TEXT NOT NULL);
CREATE TABLE opening (eco TEXT NOT NULL, name TEXT NOT NULL, epd TEXT NOT NULL);
""")
seen = 0
bands = {}
reader = csv.reader(sys.stdin)
next(reader)
for r in reader:
    seen += 1
    pid, fen, moves, rating, _, pop, plays, th = r[:8]
    rating, pop, plays = int(rating), int(pop), int(plays)
    if rating > 2000 or pop < 90 or plays < 1000:
        continue
    bands.setdefault(rating // 100, []).append((pid, fen, moves, rating, pop, plays, " " + th + " "))
rows = []
for b, items in bands.items():
    items.sort(key=lambda x: -x[5])
    rows += items[:25000]
db.executemany("INSERT INTO puzzle VALUES (?,?,?,?,?,?,?)", rows)
kept = len(rows)
# openings: a.tsv … e.tsv with columns eco, name, pgn (the epd is computed by python-chess-free replay is
# not available here, so we store the PGN and let the app match by move sequence)
n_open = 0
db.execute("DROP TABLE opening")
db.execute("CREATE TABLE opening (eco TEXT NOT NULL, name TEXT NOT NULL, pgn TEXT NOT NULL)")
for f in sorted(openings_dir.glob("[a-e].tsv")):
    with open(f) as fh:
        rd = csv.reader(fh, delimiter="\t"); next(rd)
        for eco, name, pgn in rd:
            db.execute("INSERT INTO opening VALUES (?,?,?)", (eco, name, pgn)); n_open += 1
db.executescript("""
CREATE INDEX puzzle_rating ON puzzle(rating);
""")
db.commit()
db.execute("VACUUM")
print(f"puzzles: kept {kept} of {seen}; openings: {n_open}")
