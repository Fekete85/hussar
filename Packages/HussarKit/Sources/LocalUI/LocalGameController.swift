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
    /// The likely plan (hint tier 3 and the Plan button; Learn games).
    public private(set) var plan: PlanInfo?
    /// The Plan button's card is open (plan without the candidates).
    public private(set) var showPlanCard = false

    public struct PlanInfo: Equatable, Sendable {
        public var text: String
        /// The LLM is still wording it (the template is shown meanwhile).
        public var refining: Bool
        public var source: Explanation.Source
    }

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
        clearHelp()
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
        clearHelp()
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
            let analysis = try? await sf.analyse(snapshot, depth: 14, multipv: 3)
            guard let self, version == self.positionVersion else { return }
            self.hintLoading = false
            if let analysis, var h = Hint.make(game: snapshot, analysis: analysis) {
                h.tier = max(1, self.requestedHintTier)
                h.candidates = Candidate.select(in: snapshot, analysis: analysis)
                h.bestLine = analysis.best?.pv ?? []
                self.hint = h
                self.showHintMarks()
            } else {
                self.engineProblem = true
            }
        }
    }

    private func showHintMarks() {
        guard let h = hint else { board.arrows = []; return }
        guard h.tier >= 3 else { board.arrows = []; return }
        let styles: [BoardArrow.Style] = [.best, .alternative, .alternative2]
        let cands = h.candidates.isEmpty ? [] : h.candidates
        board.arrows = cands.isEmpty ? [BoardArrow(from: h.from, to: h.to, style: .best, number: 1)]
            : cands.enumerated().map { i, c in BoardArrow(from: c.move.from, to: c.move.to, style: styles[min(i, 2)], number: i + 1) }
        if plan == nil, !h.bestLine.isEmpty { makePlan(line: h.bestLine, language: language) }
    }

    /// The language of coach texts (set by the screen from the environment locale).
    public var language: NotationLanguage = .english

    private func clearHelp() {
        hint = nil; board.arrows = []; plan = nil; showPlanCard = false
    }

    /// The Plan button (Learn): the likely plan without the candidates or arrows.
    public func requestPlan() {
        guard hintsAllowed, isOwnersTurn, !opponentThinking else { return }
        showPlanCard = true
        if plan != nil { return }
        if let h = hint, !h.bestLine.isEmpty { makePlan(line: h.bestLine, language: language); return }
        guard let sf = engines?.stockfish else { engineProblem = true; return }
        let snapshot = game, version = positionVersion, lang = language
        plan = PlanInfo(text: "", refining: true, source: .template)
        Task { [weak self] in
            let line = (try? await sf.analyse(snapshot, depth: 14))?.best?.pv ?? []
            guard let self, version == self.positionVersion else { return }
            self.makePlan(line: line, language: lang)
        }
    }

    public func closePlanCard() { showPlanCard = false }

    /// Template plan at once; the grounded LLM wording replaces it when it arrives.
    private func makePlan(line: [String], language lang: NotationLanguage) {
        guard let facts = PlanFacts.build(game: game, pv: line) else { plan = nil; return }
        plan = PlanInfo(text: PurposeTemplates.plan(facts, lang), refining: engines?.coach.transport != nil, source: .template)
        guard let coach = engines?.coach, coach.transport != nil else { return }
        let version = positionVersion
        Task { [weak self] in
            let e = await coach.plan(facts, language: lang)
            guard let self, version == self.positionVersion else { return }
            self.plan = PlanInfo(text: e.text, refining: false, source: e.source)
        }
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

    /// Who the owner is in this game (free play: the side that just moved).
    private var ownerColor: PieceColor { hasOpponent ? record.playerColor : (game.lastMove?.piece.color ?? .white) }

    /// The owner's last move (index), and the opponent's last move.
    public var lastOwnPly: Int? { game.moves.indices.last { game.moves[$0].piece.color == ownerColor } }
    public var lastTheirPly: Int? { game.moves.indices.last { game.moves[$0].piece.color != ownerColor } }

    /// "Why my move?": the purpose of the owner's last move; if weaker, the refutation and the
    /// better move; if good, why the natural (Maia) alternative is worse.
    public func askWhyMine(language: NotationLanguage) {
        guard coachAllowed, !coachBusy, let sf = engines?.stockfish, let coach = engines?.coach, let ply = lastOwnPly else { return }
        let san = game.moves[ply].san
        addCoach(.owner, language == .english ? "Why my move? (\(san))" : "Miért a lépésem? (\(SANLocalizer.display(san, in: .hungarian)))",
                 language: language, source: "owner")
        coachBusy = true
        let snapshot = game, maia = engines?.maia, rating = PlayerRating.current
        Task { [weak self] in
            let e = await Self.whyMine(game: snapshot, ply: ply, engine: sf, maia: maia, rating: rating, coach: coach, language: language)
            guard let self else { return }
            self.coachBusy = false
            self.addCoach(.coach, e.text, language: language, source: e.source.rawValue)
        }
    }

    /// "Why that move?": what the opponent's last move does, from the owner's side.
    public func askWhyTheirs(language: NotationLanguage) {
        guard coachAllowed, !coachBusy, let coach = engines?.coach, let ply = lastTheirPly else { return }
        let san = game.moves[ply].san, owner = ownerColor
        addCoach(.owner, language == .english ? "Why that move? (\(san))" : "Miért ez a lépés? (\(SANLocalizer.display(san, in: .hungarian)))",
                 language: language, source: "owner")
        coachBusy = true
        let snapshot = game
        Task { [weak self] in
            var e = Explanation(text: language == .english ? "I could not analyse this move." : "Ezt a lépést nem tudtam elemezni.", source: .template, rejected: [])
            if let before = try? GameState(fen: snapshot.startFEN, uciMoves: Array(snapshot.uciMoves.prefix(ply))),
               let facts = WhyFacts.theirs(before: before, played: snapshot.uciMoves[ply], player: owner) {
                e = await coach.why(facts, language: language)
            }
            guard let self else { return }
            self.coachBusy = false
            self.addCoach(.coach, e.text, language: language, source: e.source.rawValue)
        }
    }

    nonisolated static func whyMine(game: GameState, ply: Int, engine: StockfishEngine, maia: MaiaEngine?, rating: Int,
                                    coach: CoachService, language: NotationLanguage) async -> Explanation {
        let fail = Explanation(text: language == .english ? "I could not analyse this move." : "Ezt a lépést nem tudtam elemezni.", source: .template, rejected: [])
        guard let before = try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.prefix(ply))) else { return fail }
        let played = game.uciMoves[ply]
        var after = before
        guard (try? after.play(uci: played)) != nil,
              let a = try? await engine.analyse(before, depth: 13), let b = try? await engine.analyse(after, depth: 13),
              let bestLine = a.best?.pv else { return fail }
        let drop = (a.best?.expectedScore ?? 0.5) - (1 - (b.best?.expectedScore ?? 0.5))
        // the natural alternative: what a player of the owner's strength would most likely play
        var natural: String?, naturalDrop: Double?, naturalReply: [String] = []
        if Severity.from(drop: drop) == nil, let maia,
           let policy = try? await maia.policy(for: before, rating: rating),
           let n = policy.map(\.uci).first(where: { $0 != played }), n != bestLine.first {
            var na = before
            if (try? na.play(uci: n)) != nil, let c = try? await engine.analyse(na, depth: 13) {
                natural = n; naturalDrop = (a.best?.expectedScore ?? 0.5) - (1 - (c.best?.expectedScore ?? 0.5)); naturalReply = c.best?.pv ?? []
            }
        }
        guard let facts = WhyFacts.mine(before: before, played: played, bestLine: bestLine, replyLine: b.best?.pv ?? [], drop: drop,
                                        natural: natural, naturalDrop: naturalDrop, naturalReplyLine: naturalReply) else { return fail }
        return await coach.why(facts, language: language)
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


