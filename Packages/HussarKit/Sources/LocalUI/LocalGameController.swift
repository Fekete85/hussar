import Foundation
import Observation
import ChessCore
import BoardUI
import Persistence
import Maia
import Engine
import Coach

/// Owns one local game: rules state, board view state, the Maia opponent, Learn hints,
/// the Practice clock, autosave and notes.
@MainActor
@Observable
public final class LocalGameController {
    public private(set) var record: GameRecord
    public private(set) var game: GameState
    public let board = BoardModel()
    public private(set) var notes: [Note] = []
    public private(set) var saveError: String?
    /// Maia is choosing a move.
    public private(set) var opponentThinking = false
    /// The current Learn hint (nil until asked; tiers 1…3).
    public private(set) var hint: Hint?
    public private(set) var hintLoading = false
    /// Tier asked for while the analysis was still running.
    private var requestedHintTier = 0
    public private(set) var engineProblem = false
    /// The coach conversation of this game (persisted).
    public private(set) var coachMessages: [CoachMessage] = []
    public private(set) var coachBusy = false
    /// "Where was I?" text shown after a break (local games).
    public private(set) var recap: String?

    private let store: GameStore?
    private let engines: Engines?
    private var opponentTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    /// Bumped whenever the position changes, so late async results are dropped.
    private var positionVersion = 0

    public init(record: GameRecord, store: GameStore?, engines: Engines? = nil) throws {
        self.record = record
        self.store = store
        self.engines = engines
        game = try record.state()
        board.orientation = record.playerColor
        board.onMoveRequest = { [weak self] from, to, promo in self?.userMoved(from: from, to: to, promotion: promo) }
        board.show(game)
        notes = (try? store?.notes(gameID: record.id)) ?? []
        coachMessages = (try? store?.coachMessages(gameID: record.id)) ?? []
        updateMovable()
        // a restored Practice clock stays paused until the owner continues
        startClockTicker()
        scheduleOpponentIfNeeded()
    }

    public static func newFreeGame(store: GameStore?) throws -> LocalGameController {
        try LocalGameController(record: GameRecord(mode: .analysis, opponentName: ""), store: store)
    }

    public var isOver: Bool { game.isOver }
    public var outcome: GameOutcome? { game.outcome }
    public var hasOpponent: Bool { record.mode == .learn || record.mode == .practice }
    public var canTakeBack: Bool { (record.mode == .learn || record.mode == .analysis) && !game.moves.isEmpty && !opponentThinking }
    public var hintsAllowed: Bool { record.mode == .learn && !game.isOver }
    public var isOwnersTurn: Bool { !hasOpponent || game.sideToMove == record.playerColor }

    // MARK: Moves

    func userMoved(from: Sq, to: Sq, promotion: PieceKind?) {
        guard isOwnersTurn, !opponentThinking else { board.show(game); return }
        do {
            let mover = game.sideToMove
            try game.play(from: from, to: to, promotion: promotion)
            afterMove(by: mover)
        } catch {
            board.show(game) // illegal or stale request: redraw the truth
        }
    }

    /// Plays a move typed in standard SAN (keyboard entry).
    @discardableResult
    public func play(san: String) -> Bool {
        guard isOwnersTurn, !opponentThinking else { return false }
        let mover = game.sideToMove
        guard (try? game.play(san: san)) != nil else { return false }
        afterMove(by: mover)
        return true
    }

    private func afterMove(by mover: PieceColor) {
        board.animateLastMove(of: game)
        hint = nil
        board.arrows = []
        if var c = record.clock {
            if c.running == nil && !c.isPaused { c.start(mover.opposite, at: .now) } else { c.moveMade(by: mover, at: .now) }
            record.clock = c
        }
        recordChanged()
        scheduleOpponentIfNeeded()
    }

    public func takeBack() {
        guard canTakeBack else { return }
        opponentTask?.cancel()
        let plies = record.mode == .analysis ? 1 : (game.sideToMove == record.playerColor ? 2 : 1)
        try? game.takeBack(min(plies, game.moves.count))
        board.show(game)
        hint = nil; board.arrows = []
        recordChanged()
        scheduleOpponentIfNeeded()
    }

    public func flipBoard() { board.flip() }

    public func resign() {
        guard !game.isOver else { return }
        let loser = hasOpponent ? record.playerColor : game.sideToMove
        game.end(.resigned(winner: loser.opposite))
        recordChanged()
    }

    // MARK: Opponent (Maia)

    private func scheduleOpponentIfNeeded() {
        guard hasOpponent, !game.isOver, game.sideToMove != record.playerColor, let maia = engines?.maia else { return }
        opponentTask?.cancel()
        opponentThinking = true
        updateMovable()
        let snapshot = game, version = positionVersion
        let rating = record.opponentRating ?? PlayerRating.adaptiveOpponent
        let fast = engines?.fastOpponent ?? false
        opponentTask = Task { [weak self] in
            let started = ContinuousClock.now
            let move = try? await maia.sampleMove(for: snapshot, rating: rating, opponentRating: PlayerRating.current)
            // a short, natural pause: longer in busy positions
            let busy = Double(snapshot.legalUCIMoves.count) / 40
            let pause: Duration = fast ? .milliseconds(30) : .milliseconds(Int(600 + Double.random(in: 0...900) + 900 * min(busy, 1)))
            try? await Task.sleep(until: started + pause, clock: .continuous)
            guard let self, !Task.isCancelled, version == self.positionVersion else { return }
            self.opponentThinking = false
            if let move, (try? self.game.play(uci: move)) != nil {
                self.afterMove(by: snapshot.sideToMove)
            } else {
                self.engineProblem = true
                self.updateMovable()
            }
        }
    }

    // MARK: Hints (Learn only)

    /// Shows the next hint tier; the first request asks Stockfish.
    public func requestHint() {
        guard hintsAllowed, isOwnersTurn, !opponentThinking else { return }
        if hintLoading { requestedHintTier = min(requestedHintTier + 1, 3); return }
        if var h = hint {
            guard h.tier < 3 else { return }
            h.tier += 1
            hint = h
            showHintMarks()
            return
        }
        guard let sf = engines?.stockfish else { engineProblem = true; return }
        hintLoading = true
        requestedHintTier = 1
        let snapshot = game, version = positionVersion
        Task { [weak self] in
            let analysis = try? await sf.analyse(snapshot, depth: 14)
            guard let self, version == self.positionVersion else { return }
            self.hintLoading = false
            if let analysis, var h = Hint.make(game: snapshot, analysis: analysis) {
                h.tier = max(1, self.requestedHintTier)
                self.hint = h
                self.showHintMarks()
            } else {
                self.engineProblem = true
            }
        }
    }

    private func showHintMarks() {
        guard let h = hint else { board.arrows = []; return }
        board.arrows = h.tier >= 3 ? [BoardArrow(from: h.from, to: h.to, style: .hint)] : []
    }

    // MARK: Clock (Practice)

    public var clockPaused: Bool { record.clock?.isPaused ?? false }

    public func pauseClock() {
        guard var c = record.clock, c.running != nil else { return }
        c.pause(at: .now); record.clock = c; save()
    }

    public func resumeClock() {
        guard var c = record.clock, c.isPaused, !game.isOver else { return }
        c.resume(at: .now); record.clock = c; save()
    }

    private func startClockTicker() {
        guard record.clock != nil else { return }
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let c = self.record.clock, !self.game.isOver else { continue }
                if let flagged = c.flagged(at: .now) {
                    self.opponentTask?.cancel(); self.opponentThinking = false
                    self.game.end(.timeout(winner: flagged.opposite))
                    var stopped = c; stopped.pause(at: .now); self.record.clock = stopped
                    self.recordChanged()
                }
            }
        }
    }

    // MARK: Coach (Learn games; any finished local game)

    public var coachAllowed: Bool { record.mode == .learn || record.mode == .analysis || game.isOver }

    /// "Why?": explains the owner's last move (a mistake, or fine).
    public func askWhy(language: NotationLanguage) {
        guard coachAllowed, !coachBusy, let sf = engines?.stockfish, let coach = engines?.coach else { return }
        let ownerPlies = game.moves.indices.filter { hasOpponent ? game.moves[$0].piece.color == record.playerColor : true }
        guard let ply = ownerPlies.last else { return }
        let question = language == .english ? "Why? (\(game.moves[ply].san))" : "Miért? (\(SANLocalizer.display(game.moves[ply].san, in: .hungarian)))"
        addCoach(.owner, question, language: language, source: "owner")
        coachBusy = true
        let snapshot = game
        Task { [weak self] in
            let text = await Self.whyText(game: snapshot, ply: ply, engine: sf, coach: coach, language: language)
            guard let self else { return }
            self.coachBusy = false
            self.addCoach(.coach, text.text, language: language, source: text.source.rawValue)
        }
    }

    nonisolated static func whyText(game: GameState, ply: Int, engine: StockfishEngine, coach: CoachService, language: NotationLanguage) async -> Explanation {
        guard let before = try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.prefix(ply))),
              var after = Optional(before), let played = try? after.play(uci: game.uciMoves[ply]),
              let a = try? await engine.analyse(before, depth: 13), let b = try? await engine.analyse(after, depth: 13),
              let best = a.best?.pv.first else {
            return Explanation(text: language == .english ? "I could not analyse this move." : "Ezt a lépést nem tudtam elemezni.", source: .template, rejected: [])
        }
        let drop = (a.best?.expectedScore ?? 0.5) - (1 - (b.best?.expectedScore ?? 0.5))
        if let sev = Severity.from(drop: drop), best != played.uci,
           let facts = FactSet.build(before: before, played: played.uci, best: best, reply: b.best?.pv.first, severity: sev) {
            return await coach.explain(facts, language: language)
        }
        var c = before
        let bestSAN = (try? c.play(uci: best))?.san ?? best
        let san = played.san
        if language == .english {
            return Explanation(text: best == played.uci ? "\(san) was the best move here. Well played!" : "\(san) was a fine move. \(bestSAN) was also good.", source: .template, rejected: [])
        }
        let hs = SANLocalizer.display(san, in: .hungarian), hb = SANLocalizer.display(bestSAN, in: .hungarian)
        return Explanation(text: best == played.uci ? "\(Templates.cap(Templates.art(hs))) \(hs) volt itt a legjobb lépés. Szép volt!"
                           : "\(Templates.cap(Templates.art(hs))) \(hs) jó lépés volt. \(Templates.cap(Templates.art(hb))) \(hb) is jó lett volna.", source: .template, rejected: [])
    }

    /// A free question about the current position (Learn games).
    public func ask(_ question: String, language: NotationLanguage) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard coachAllowed, !q.isEmpty, !coachBusy, let sf = engines?.stockfish, let coach = engines?.coach else { return }
        addCoach(.owner, q, language: language, source: "owner")
        coachBusy = true
        let snapshot = game, player = hasOpponent ? record.playerColor : game.sideToMove
        Task { [weak self] in
            let best = try? await sf.analyse(snapshot, depth: 12).best?.pv.first
            let facts = PositionFacts.build(game: snapshot, player: player, bestMove: best, note: nil)
            let e = await coach.answer(q, facts: facts, language: language)
            guard let self else { return }
            self.coachBusy = false
            self.addCoach(.coach, e.text, language: language, source: e.source.rawValue)
        }
    }

    /// "Where was I?" after a break: a short recap of the position (the note is shown verbatim).
    public func makeRecap(language: NotationLanguage) {
        guard !game.isOver, let coach = engines?.coach else { return }
        let snapshot = game, player = hasOpponent ? record.playerColor : game.sideToMove
        let facts = PositionFacts.build(game: snapshot, player: player, bestMove: nil, note: notes.last?.text)
        Task { [weak self] in
            let e = await coach.recap(facts, language: language)
            self?.recap = e.text
        }
    }

    public func dismissRecap() { recap = nil }

    private func addCoach(_ role: CoachMessage.Role, _ text: String, language: NotationLanguage, source: String) {
        try? store?.appendCoach(role, text: text, gameID: record.id, language: language.rawValue, source: source)
        coachMessages = (try? store?.coachMessages(gameID: record.id))
            ?? coachMessages + [CoachMessage(id: UUID(), role: role, text: text, language: language.rawValue, source: source, date: .now)]
    }

    // MARK: Notes

    public func addNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        try? store?.addNote(t, gameID: record.id)
        notes = (try? store?.notes(gameID: record.id)) ?? notes
    }

    // MARK: Persistence and lifecycle

    /// Called after every move and when the app deactivates or quits.
    public func save() {
        do { try store?.save(record, isOpen: !game.isOver); saveError = nil } catch { saveError = error.localizedDescription }
    }

    /// The app went to the background: pause the clock, stop thinking, save.
    public func appDidDeactivate() {
        pauseClock()
        save()
    }

    public func stop() {
        opponentTask?.cancel(); clockTask?.cancel()
    }

    private func recordChanged() {
        positionVersion += 1
        let wasOver = record.outcome != nil
        record.uciMoves = game.uciMoves
        record.outcome = game.outcome
        record.updatedAt = .now
        if !wasOver, let o = game.outcome, hasOpponent { updateRating(o) }
        if game.isOver { clockTask?.cancel() }
        updateMovable()
        save()
    }

    private func updateRating(_ o: GameOutcome) {
        guard o != .aborted, game.moves.count >= 6 else { return }
        let score: Double = o.winner == nil ? 0.5 : (o.winner == record.playerColor ? 1 : 0)
        PlayerRating.current = PlayerRating.updated(PlayerRating.current, opponent: record.opponentRating ?? PlayerRating.adaptiveOpponent, score: score)
    }

    private func updateMovable() {
        if game.isOver || opponentThinking { board.movableSide = nil; return }
        board.movableSide = hasOpponent ? (game.sideToMove == record.playerColor ? game.sideToMove : nil) : game.sideToMove
    }
}


