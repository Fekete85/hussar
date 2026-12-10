# GOAL – Mac chess trainer and player (working name: `sakk`)

This is the standing brief for building the app. Read it at the start of every session and again
after every context compaction. It records the owner's decisions (2026-12-10); change it only
with the owner's approval, and note every change in "Change log" at the end.

## 1. Mission

A native macOS app for a **beginner who knows the rules** and wants to learn chess. It plays
at the owner's level, explains mistakes in plain English or Hungarian, and trains tactics. It
also lets the owner play people on Lichess. It must work **fully offline**: Lichess play is the
only feature that needs the network. The app must be **beautiful and friendly**, with animated
moves.

The owner often plays beside their work. They leave a game in the background for hours and come
back to it later. Learning must never be rushed by a clock.

## 2. Fixed decisions (do not reopen)

| Area | Decision |
|---|---|
| Platform | macOS only, native **Swift + SwiftUI**, Apple silicon (owner's Mac: M5 Max, 36 GB). No Windows, no iOS/iPad. |
| Rules / notation | `chesskit-swift` (MIT) for move generation, FEN, PGN and SAN. |
| Analysis engine | **Stockfish 19** (GPL-3), bundled, driven over UCI. `chesskit-engine` (MIT) may be used or adapted (it ships Stockfish 17; update it). |
| Human-like opponent | **Maia-3** (CSSLab, May 2026), converted to Core ML (or ONNX Runtime as a fallback). It plays at a chosen rating from 600 to 2600. |
| Explanations | Local LLM through **LM Studio**'s OpenAI-compatible API (`http://localhost:1234/v1`). Default model: `qwen/qwen3.6-35b-a3b` (installed). The endpoint and model are settings. |
| LLM role | **The LLM never analyses chess.** Code computes the facts (evaluation, best line, motifs). The LLM only turns those facts into friendly prose. |
| Online play | **Lichess Board API** with the owner's normal account (OAuth2 PKCE, token in the Keychain). No own server, no P2P. |
| Fair play | In **any** Lichess game (live or correspondence) all assistance is off: no engine, no Maia, no LLM, no hints, no analysis of that position. Analysis is allowed after the game ends. |
| Graphics | **Higgsfield** (MCP tools; owner allows unlimited use) for all original art and sound effects. **One** visual theme, **2D** only, no theme picker, no 3D. |
| Languages | Complete **English and Hungarian** UI and coach. The default follows the system, with an override in Settings. |
| Distribution | Developer ID signed and **notarized** (owner has Apple Developer membership). Reuse the MacCommander release tooling as reference (`20_Projects/maccommander/.src/scripts/`, `ASSETS.md`), copying and adapting it, not sharing it. |

## 3. Game modes and time

| Mode | Where | Clock | Help |
|---|---|---|---|
| **Learn** | local, vs Maia | **none**; pause any time | tiered hints, takeback, coach chat, "why?" questions |
| **Practice** | local, vs Maia | optional (rapid, classical, custom) | none during the game; full review after it |
| **Correspondence** | Lichess | 1–14 days per move | none (fair play) |
| **Rapid / Classical** | Lichess | real time | none (fair play) |

Also support direct challenges to Lichess friends, including unlimited games if the Board API
accepts them (verify). Respect the Board API time-control limits: random seeks are
rapid/classical/correspondence only.

## 4. Features (v1.0 scope)

**Board and play**
- 2D board with click-click and drag-and-drop moves, legal-move dots, last-move and check
  highlights, promotion picker, board flip, and coordinates.
- Localized SAN for display (EN: K Q R B N; HU: K V B F H). Storage and protocols use standard
  SAN, UCI and PGN.
- Tiered hints in Learn mode: (1) "something is hanging / there is a tactic", (2) which piece or
  square, (3) the move with an arrow.

**Opponent (Maia-3)**
- A rating picker plus an **adaptive** option: the app estimates the owner's rating from results
  and sets Maia slightly above it.
- Moves are sampled from Maia's policy, so games vary. A short, natural "thinking" delay.

**Review and coach**
- After every game (local or Lichess), Stockfish finds inaccuracies, mistakes and blunders by
  evaluation drop. The coach explains the **3 most important ones** first, with "show more"
  for the rest.
- A motif detector in code supplies the facts: hanging pieces, forks, pins, skewers, discovered
  attacks, mate threats, back-rank weakness, and simple material changes.
- **Retry your mistake:** turn a mistake into a puzzle from the owner's own position.
- **"Where was I?"** In a local game, after returning from an idle period, a 2–3 sentence recap
  of the position and of the plan the owner wrote or discussed. In a Lichess game, show only the
  owner's own notes (no AI).
- Per-game notes ("my plan: …") in every mode.
- A **fallback** when LM Studio is not running or fails validation: template explanations built
  from the motif facts (EN/HU). The app never breaks without the LLM.
- **Hallucination guard:** each square, piece and move the LLM mentions must appear in the fact
  set. Otherwise retry once, then use the fallback.

**Training**
- Lichess puzzle database (CC0) in SQLite. Bundle a beginner-relevant subset; the design decides
  the size (default: rating ≤ 2000, good popularity, all themes).
- Filter by theme and by difficulty around the owner's level.
- Spaced repetition for missed puzzles and for "retry your mistake" puzzles.
- Basic endgame drills vs Stockfish: KQ–K, KR–K, and key king-and-pawn endings.
- Opening names from the Lichess `chess-openings` dataset (CC0). Show the opening name only; no
  repertoire trainer in v1.0.

**Lichess**
- Sign in with OAuth2 PKCE (scopes: `board:play`, `challenge:read`, `challenge:write`). Store
  the token in the Keychain. Provide sign-out.
- Seek and play rapid, classical and correspondence games. Challenge friends and accept
  challenges. Several correspondence games at once.
- An event stream while the app runs, plus a resync after sleep or wake. Obey rate limits: one
  request at a time, and wait 60 s on HTTP 429.
- macOS notifications when it is the owner's move or a challenge arrives.
- **Menu bar extra:** "Your move: N games". Optional launch at login (`SMAppService`).
- A finished Lichess game is imported automatically for review.
- Do not put personal data in the User-Agent: use `<AppName>/<version>`.

**Background behaviour and persistence**
- Autosave after every move and on deactivate/quit. A relaunch restores the open game, notes and
  coach history exactly.
- When the app is inactive: Stockfish stops, Maia is idle, and no LLM calls are made. LLM
  requests set LM Studio's idle TTL so the model can unload while the owner works.

## 5. Look and feel

- **One** original theme, friendly and calm. Window chrome follows macOS light/dark; the board
  and pieces keep one design.
- **Animations:**
  - pieces glide on a move (about 0.2–0.3 s, spring or ease-out);
  - captures fade and scale;
  - castling moves both pieces, and en passant removes the pawn visibly;
  - the promotion picker animates;
  - a soft pulse on check;
  - hint and analysis arrows draw in;
  - animated board flip and a friendly game-end card.
  - Respect **Reduce Motion**.
- Smooth at 120 Hz. Engine and model work never block the main thread.
- Sounds for move, capture, check, castle, game end and notification. A setting turns them off.
- **Higgsfield assets:**
  - an original 2D **piece set**: classic Staunton silhouettes for instant recognition, SVG
    preferred or else high-resolution transparent PNG, readable at 32 px, both colours
    consistent;
  - a board texture or colours;
  - the app icon;
  - a friendly **coach character** for the coach panel;
  - onboarding and empty-state illustrations;
  - the sound effects.
  - Use one written **style guide**, reused word for word in every prompt.
  - Keep sources unmodified in `Assets/Source/`.
  - Document every asset, prompt, model and credit use in `ASSETS.md` (MacCommander format).
  - Never copy or imitate an existing chess site's or app's piece set or branding.
- Onboarding: choose the language, a short self-assessment plus 5 calibration puzzles to set the
  starting level, and a check that LM Studio is reachable, with a how-to if it is not.
- Accessibility: VoiceOver labels for squares and pieces, and keyboard move entry (type SAN).

## 6. Process (vault rules, size **L**)

Announce: **"Méret: L → flow: spike → PRD+ADR [Stop 1] → Design Doc + work plan + visual
direction [Stop 2] → autonomous milestones."**

1. **Setup:**
   - Create the status card `01_Memory/folyamatban/sakk.md` (from `90_Templates/FOLYAMAT.md`)
     and one sub-card per phase or milestone, `sakk-NN-<part>.md` with `szulo: "[[sakk]]"`.
   - Update the cards' `status`, `frissitve`, `kovetkezo` and "Hol tartunk" **after every step**.
2. **M0 Spike (de-risk, no UI).** Every check prints its evidence:
   - Stockfish 19 builds as a universal binary and answers UCI from Swift.
   - Maia-3: convert to Core ML. On at least 200 positions across 3 ratings, the top-1 move
     agrees with the Python reference at **≥ 99 %**. Check the weights licence.
   - LLM: generate EN and HU explanations from fact sets for 15 positions; validator results;
     latency. **The owner rates the Hungarian quality.** If it is poor, compare at least one
     other LM Studio model.
   - Lichess: PKCE sign-in and a Board API event stream against the owner's account. The owner
     does the login.
   - Write the spike report to `docs/spike/`.
3. **[Stop 1]** PRD and ADRs (engine integration, Maia runtime, LLM grounding, persistence,
   module boundaries for fair play), the spike report, and every open decision in **one**
   AskUserQuestion:
   - the app name and bundle id;
   - the minimum macOS version (default 26);
   - the LLM model;
   - licence and distribution: GPL-3 open source vs private use, and whether an update feed or
     website goes on blackit;
   - a GitHub remote;
   - the puzzle subset size.
4. **[Stop 2]** Design Doc, work plan (3–8 milestones) and **visual direction**: the style guide
   plus 2–3 Higgsfield candidates each for the pieces, the board and the icon. Approval of this
   stop is batch approval for execution.
5. **Execution, one milestone at a time:**
   - Implement, run tests and quality checks, commit, journal.
   - Check UI changes visually: take screenshots in **both** languages and inspect them.
   - Default milestone order:
     1. app shell, board and animations, i18n, persistence;
     2. Learn/Practice vs Maia;
     3. review, coach and the hallucination guard;
     4. puzzles, spaced repetition and endgames;
     5. Lichess, notifications and the menu bar;
     6. final art, sounds, accessibility, performance, release.
6. **Rules that apply throughout:**
   - Commit messages are in English and end with the attribution trailer.
   - **commit and push are separate commands.**
   - `README.md` (English) is updated in the same commit as the change it describes.
   - No secrets in files.
   - Code is in `.src/`, docs in `.src/docs/`.
   - Project note `20_Projects/sakk/sakk.md` (operations and context) vs `.src/CLAUDE.md` (code
     internals): link between them, never duplicate.
   - After each milestone: a `LOG.md` entry through **journal-keeper**, then the vault
     generators.

### Escalate (stop and ask the owner) when
- a check fails and two fix attempts did not solve it, or a fixed decision (section 2) looks wrong;
- the scope would change;
- **any server change** (blackit): only through the **deployer** with approval;
- anything is published externally (GitHub push to a new remote, website, release);
- a step needs the owner's hands: Lichess login, notarization credentials, Hungarian quality
  rating, a visual choice.

## 7. Testing

- Unit tests with Swift Testing:
  - SAN localization, PGN round trip, clock and resume logic;
  - the motif detector, on a fixture set of at least 40 positions with known motifs;
  - the hallucination validator;
  - the spaced-repetition scheduler;
  - the Lichess client against mocked HTTP, including the 429 handling.
- Integration tests:
  - the Stockfish wrapper;
  - Maia parity on a fixture subset;
  - the LLM client against recorded fixtures. No live LLM is needed for the test suite.
- **Fair-play guard:**
  - the online-game module **cannot import** the engine, Maia or coach modules (separate SPM
    targets, checked by the build);
  - a UI test shows that no hint or analysis control exists during an online game.
- UI tests (XCUITest) for the main flows: onboarding, a Learn game, review, a puzzle, and
  resume after relaunch.
- **Offline test:** with networking disabled, every feature except Lichess works, and Lichess
  shows a friendly offline state.

## 8. Definition of Done (v1.0)

The goal is met when **every** item below is shown with its check and the observed result:

| # | Item | Check |
|---|---|---|
| D1 | Builds clean | Release build of the universal binary; 0 errors, 0 warnings in project code |
| D2 | Tests green | Full test suite exit code 0; the count of tests printed |
| D3 | Maia parity | ≥ 99 % top-1 agreement on the 200-position fixture |
| D4 | Learn game | UI test: full game vs Maia in Learn mode, hints and takeback used |
| D5 | Resume | UI test: quit mid-game, relaunch, same position, notes and coach history |
| D6 | Review and coach | Review of a fixture game gives EN and HU explanations that pass the validator; the fallback works with LM Studio stopped |
| D7 | Training | Puzzles by theme and level, the spaced-repetition queue and an endgame drill work; UI test passes |
| D8 | Lichess | The owner confirms a real rapid game and a correspondence move were played through the app, with notifications and the menu bar count |
| D9 | Fair play | Module-boundary build check and online-game UI test pass |
| D10 | Offline | Offline test passes (output printed) |
| D11 | Look and feel | Screenshots of every main screen in EN and HU reviewed; animations and Reduce Motion verified; `ASSETS.md` complete |
| D12 | Release | Notarized, stapled build (`spctl -a -vv` accepted) installed in `/Applications`, and **the owner confirms** it works on their Mac |

Print the final DoD table with the evidence in **one** message, then do the closing journal entry
and set the status card to `kesz`.

## Background and sources (research of 2026-12-10)

- Stockfish 19 (2026-09): https://stockfishchess.org/blog/2026/stockfish-19/
- Maia-3 (2026-05, open source): https://lichess.org/@/ashtonanderson/blog/introducing-maia-3-free-and-open-source/vCPPRtX3 ·
  https://github.com/CSSLab/maia3 · ONNX port: https://huggingface.co/bqrio/maia3-onnx
- Leela Chess Zero (not used, reference): https://github.com/LeelaChessZero/lc0
- Lichess Board API: https://lichess.org/api · https://lichess.org/@/lichess/blog/welcome-lichess-boards/XlRW5REA
- Swift packages: https://github.com/chesskit-app/chesskit-swift · https://swiftpackageregistry.com/chesskit-app/chesskit-engine
- Engine + LLM hybrid coaching: ShashGuru, MATE (arXiv 2411.06655). An LLM alone loses track
  of the board, which is why the LLM only puts engine facts into words.

## Starting command

Run in auto mode, from the vault root (`~/Claude`):

```
/goal Build the macOS chess trainer "sakk" to v1.0 exactly as specified in 20_Projects/sakk/.src/docs/GOAL.md. Read that file before starting and again after every context compaction: it holds the fixed decisions, scope, process and Definition of Done. Follow its process: M0 spike first, then Stop 1 (spike report, PRD, ADRs, open decisions) and Stop 2 (Design Doc, work plan, visual direction with Higgsfield candidates), each as one AskUserQuestion, waiting for the owner's answer; after Stop 2 run the milestones autonomously. Keep the vault rules: update 01_Memory/folyamatban/sakk*.md after every step, LOG.md via journal-keeper after every milestone, English commit messages, commit and push as separate commands, no server change or external publishing without the owner's explicit approval (deployer for blackit). Never give any AI assistance in Lichess games. The goal is met only when one final message prints the GOAL.md Definition of Done table D1-D12 with, for every item, the exact command or check run and its observed passing result, and the owner has confirmed in this conversation that the installed notarized build works on their Mac. The goal is impossible if the owner rejects the plan at a Stop or declares the project stopped. Or stop after 250 turns.
```

The evaluator reads only the conversation, never files: always print the evidence. The goal
resumes with `claude --continue`; the turn count then starts again.

## Stop 1 decisions (owner, 2026-12-10)
| Decision | Answer |
|---|---|
| App name | **Huszár** (HU) / **Hussar** (EN); full name "Huszár: Learn Chess"; bundle id `hu.fekete.hussar` (project folder and repo stay `sakk`) |
| Minimum macOS | **27** |
| LLM model | Hungarian rated weak with Qwen3.6-35B → compared with Qwen3.8-27B; **Stop 2: default `qwen/qwen3.8-27b`** (setting, Qwen3.6 selectable) |
| Licence / distribution | **Open source, AGPL-3.0**, GitHub + download page / update feed on blackit (deployer, separate approval) |
| GitHub remote | yes (public, after the owner approves the repo name) |
| Puzzle subset | rating ≤ 2000, popularity ≥ 80, ≥ 500 plays, all themes |

## Change log
- 2026-12-10 – First version, from the owner's decisions in the planning conversation.
- 2026-12-10 – Stop 1 decisions recorded (table above); no fixed decision changed.
- 2026-12-10 – Stop 2 (owner): Design Doc and work plan approved (batch approval for M1–M6);
  public repo `Fekete85/hussar` with a push after each milestone; visual direction: pieces A,
  board A, icon B; **default LLM changed from qwen3.6-35b-a3b to qwen3.8-27b** (§2 table superseded
  on this point, by the owner's choice).
- 2026-12-10 – Owner decisions after M6: **D1 = arm64 app + universal Stockfish helper** (macOS 27
  runs only on Apple silicon; forcing x86_64 makes Xcode warn on every target); GitHub release
  v1.0.0 approved; the blackit download page / update feed becomes a separate later task.
- 2026-12-10 – The owner confirmed the installed notarized 1.0.0 works (D12). D8 (live Lichess
  test) is moved into version 1.1 (`docs/GOAL-1.1.md`, E11) by the owner's decision.
- 2026-12-10 – Owner additions during M6: a move sound per piece kind, and a capture animation.
