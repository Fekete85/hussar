import Foundation
import Observation
import ChessCore
import BoardUI
import Persistence
import Training

/// Puzzles by theme and level, and the spaced-repetition queue (missed puzzles, own mistakes).
@MainActor
@Observable
public final class PuzzleController {
    public enum Source: Hashable { case practice, queue }
    public enum Feedback: Equatable { case none, correct, wrong, solved, failed }

    public var source: Source = .practice { didSet { next() } }
    public var theme: String? { didSet { if source == .practice { next() } } }
    /// Difficulty offset from the owner's level (−200 … +200).
    public var levelOffset = 0 { didSet { if source == .practice { next() } } }
    public let board = BoardModel()
    public private(set) var session: PuzzleSession?
    public private(set) var feedback: Feedback = .none
    public private(set) var cardID: String?
    public private(set) var dueCount = 0
    public private(set) var solvedToday = 0
    public private(set) var unavailable = false
    private var started = Date()
    private var recent: Set<String> = []
    private let store: GameStore?
    private let engines: Engines?
    /// UI-test hooks (`-uitestHooks`): expose the expected and a wrong move; `-cardsDueNow`: missed
    /// puzzles are due at once instead of tomorrow.
    public let testHooks: Bool
    private let allDue: Bool

    public init(store: GameStore?, engines: Engines?, testHooks: Bool = false, allDue: Bool = false) {
        self.store = store; self.engines = engines; self.testHooks = testHooks; self.allDue = allDue
        board.onMoveRequest = { [weak self] f, t, p in self?.move(from: f, to: t, promotion: p) }
        refreshDue()
        next()
    }

    public var themes: [String] { PuzzleThemes.all }

    public var targetRange: ClosedRange<Int> {
        let center = PlayerRating.current + levelOffset
        return max(400, center - 150)...min(2000, center + 150)
    }

    private var dueDate: Date { .now }
    /// A missed puzzle comes back tomorrow (UI tests: immediately).
    private var missedDelay: TimeInterval { allDue ? 0 : 86_400 }

    public func refreshDue() { dueCount = min((try? store?.cards(dueBy: dueDate).count) ?? 0, SpacedRepetition.dailyLimit) }

    /// Test hook: the solution move, and a legal move that is not the solution.
    public var hookExpected: String? { testHooks ? session?.expected : nil }
    public var hookWrong: String? {
        guard testHooks, let s = session, let want = s.expected else { return nil }
        return s.game.legalUCIMoves.first { u in
            var g = s.game
            return u != want && (try? g.play(uci: u))?.isMate == false
        }
    }

    /// Loads the next puzzle (practice) or the next due card (queue).
    public func next() {
        feedback = .none
        board.arrows = []
        session = nil; cardID = nil
        if source == .queue {
            refreshDue()
            guard let card = (try? store?.cards(dueBy: dueDate))?.first(where: { $0.due <= dueDate }) else { show(nil); return }
            cardID = card.id
            if card.kind == "puzzle", let p = engines?.puzzles?.puzzle(id: String(card.id.dropFirst("puzzle-".count))) {
                show(try? PuzzleSession(p))
            } else {
                show(try? PuzzleSession(fen: card.fen, solution: card.solution, id: card.id))
            }
        } else {
            guard let db = engines?.puzzles else { unavailable = true; show(nil); return }
            let p = db.puzzles(theme: theme, rating: targetRange, exclude: recent, limit: 1).first
            if let p { recent.insert(p.id) }
            show(p.flatMap { try? PuzzleSession($0) })
        }
    }

    private func show(_ s: PuzzleSession?) {
        session = s
        guard let s else { board.movableSide = nil; board.sync([:]); return }
        board.orientation = s.solver
        board.show(s.game)
        board.movableSide = s.solver
        started = .now
    }

    func move(from: Sq, to: Sq, promotion: PieceKind?) {
        guard var s = session, s.result == .inProgress else { return }
        let uci = from.name + to.name + (promotion.map { ["queen": "q", "rook": "r", "bishop": "b", "knight": "n"][$0.rawValue]! } ?? "")
        let attempt = s.attempt(uci)
        if attempt.correct {
            // show the owner's move first, then the reply
            var shown = s.game
            if attempt.reply != nil { try? shown.takeBack(1) }
            board.animateLastMove(of: shown)
            session = s
            feedback = s.result == .solved ? .solved : .correct
            if let reply = attempt.reply {
                board.movableSide = nil
                let final = s.game
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    self?.board.animateLastMove(of: final)
                    if self?.session?.result == .inProgress { self?.board.movableSide = final.sideToMove }
                }
            }
            if s.result == .solved { finish(solved: true) }
        } else {
            session = s
            board.show(s.game)
            feedback = .failed
            if let want = s.expected, let f = Sq(String(want.prefix(2))), let t = Sq(String(want.dropFirst(2).prefix(2))) {
                board.arrows = [BoardArrow(from: f, to: t, style: .best)]
            }
            board.movableSide = nil
            finish(solved: false)
        }
    }

    private func finish(solved: Bool) {
        guard let s = session else { return }
        let seconds = Date().timeIntervalSince(started)
        if solved { solvedToday += 1 }
        if s.puzzle.rating > 0 {
            PlayerRating.current = PlayerRating.updated(PlayerRating.current, opponent: s.puzzle.rating, score: solved ? 1 : 0, k: 12)
        }
        if let id = cardID, let card = (try? store?.allCards())?.first(where: { $0.id == id }) {
            let st = SpacedRepetition.review(.init(intervalDays: card.intervalDays, ease: card.ease, reps: card.reps, lapses: card.lapses, due: card.due),
                                             grade: SpacedRepetition.grade(solved: solved, seconds: seconds), now: .now)
            card.intervalDays = st.intervalDays; card.ease = st.ease; card.reps = st.reps; card.lapses = st.lapses; card.due = st.due
            try? store?.saveCards()
        } else if !solved, s.puzzle.rating > 0 {
            // a missed puzzle comes back tomorrow
            try? store?.addCard(id: "puzzle-\(s.puzzle.id)", kind: "puzzle", fen: s.puzzle.fen, solution: s.puzzle.moves,
                                themes: s.puzzle.themes, rating: s.puzzle.rating, due: .now.addingTimeInterval(missedDelay))
        }
        board.movableSide = nil
        refreshDue()
    }
}

/// The puzzle themes offered in the filter (Lichess theme keys), with EN/HU names in the catalog.
public enum PuzzleThemes {
    public static let all = ["fork", "pin", "skewer", "discoveredAttack", "hangingPiece", "mateIn1", "mateIn2", "backRankMate",
                             "sacrifice", "deflection", "attraction", "trappedPiece", "promotion", "endgame", "opening", "middlegame"]
}
