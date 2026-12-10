# Changelog

## 1.1.3 – 2026-12-10
- **Review right after a Lichess game:** the end card of a finished Lichess game opens its review
  (mistakes explained, retry cards) at once; analysis stays impossible while a game runs.
- **Fix:** returning to the lobby showed a raw "cancelled" network error (the seek request is
  cancelled on purpose when the game starts); Lichess errors are now short messages.

## 1.1.2 – 2026-12-10
- The browser page after the Lichess sign-in has the app's look: its icon, ivory and forest green
  over a faint board pattern, light and dark mode, English or Hungarian by the browser's language;
  a clear page when sign-in fails.

## 1.1.1 – 2026-12-10
- **Fix:** Lichess sign-in redirected to `localhost:0` and never completed: the local sign-in
  listener got its connection handler after it was started, so it never became ready. The handler
  is now set first; if no port opens, sign-in reports an error instead of opening a broken link.

## 1.1.0 – 2026-12-10
From the owner's feedback on 1.0 ([brief](docs/GOAL-1.1.md), [design](docs/design/v1.1-coach-and-board.md)).

- **Hint with alternatives** (Learn): the best move and up to two genuinely good alternatives, with
  numbered arrows in distinct colours, "best / also good / playable but slower" and what each move
  does; "Only one good move here" when that is the case.
- **Plan**: the likely plan of the next moves in the hint card and on its own Plan button, next to
  your own note ("Your plan: …").
- **"Why my move?"** explains the purpose of your move (threats, defence, development, centre,
  castling, open files, passed pawns, what it prepares); for a weaker move the refutation and the
  better move; for a good move why the natural (human-likely) alternative is worse.
  **"Why that move?"** explains your opponent's last move from your side.
- **Captured-pieces trays** above and below the board with the material balance; a captured piece
  flies into its tray (Reduce Motion: it fades). In games, review, puzzles and Lichess games.
- **Quick new game** on the end card: New game (same settings) and Swap colours; after a Lichess
  game a new seek with the same time control, or back to the lobby.
- All facts still come from code; every new explanation is checked by the grounding validator and
  falls back to EN/HU templates. No assistance of any kind in Lichess games; no hints or "why" in
  Practice games before they end.

## 1.0.0 – 2026-12-10
First release: Learn and Practice against Maia-3, review and coach, puzzles, endgame drills,
Lichess play without assistance, EN/HU.
