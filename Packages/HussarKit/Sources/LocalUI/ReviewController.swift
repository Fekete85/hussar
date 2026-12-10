import Foundation
import Observation
import ChessCore
import BoardUI
import Persistence
import Engine
import Coach

/// Post-game review: finds the owner's mistakes, explains the 3 biggest first, shows positions,
/// and turns a mistake into a training card ("Retry your mistake").
@MainActor
@Observable
public final class ReviewController {
    public let record: GameRecord
    public let game: GameState
    public let board = BoardModel()
    public private(set) var items: [ReviewItem] = []
    public private(set) var progress = 0.0
    public private(set) var running = false
    public private(set) var failed = false
    public private(set) var explanations: [Int: Explanation] = [:]
    public var showAll = false
    public private(set) var selected: Int?
    /// Cards added in this review (observed, so the buttons update).
    private var added: Set<String> = []
    private let store: GameStore?
    private let engines: Engines?
    private var language: NotationLanguage = .english

    public init(record: GameRecord, store: GameStore?, engines: Engines?) throws {
        self.record = record; self.store = store; self.engines = engines
        game = try record.state()
        board.orientation = record.playerColor
        board.movableSide = nil
        board.show(game)
    }

    /// Owner's side; free play reviews both sides.
    var player: PieceColor? { record.mode == .analysis ? nil : record.playerColor }

    public var topItems: [ReviewItem] { Array(items.prefix(3)) }
    public var moreItems: [ReviewItem] { Array(items.dropFirst(3)) }

    public func start(language: NotationLanguage) {
        self.language = language
        guard !running, items.isEmpty, let sf = engines?.stockfish else { failed = engines?.stockfish == nil; return }
        running = true
        let g = game, side = player
        Task { [weak self] in
            do {
                let found = try await Review.run(g, player: side, engine: sf, depth: 13) { p in
                    Task { @MainActor in self?.progress = p }
                }
                guard let self else { return }
                self.items = Review.ranked(found)
                self.running = false
                if let first = self.items.first { self.select(first.ply) }
                for item in self.topItems { await self.explain(item) }
            } catch {
                self?.running = false; self?.failed = true
            }
        }
    }

    public func explanationNeeded(_ item: ReviewItem) {
        guard explanations[item.ply] == nil else { return }
        Task { await explain(item) }
    }

    private func explain(_ item: ReviewItem) async {
        guard explanations[item.ply] == nil, let coach = engines?.coach else { return }
        explanations[item.ply] = await coach.explain(item.facts, language: language)
    }

    /// Shows the position before the move, the played move (red) and the better move (gold).
    public func select(_ ply: Int) {
        guard let item = items.first(where: { $0.ply == ply }),
              let before = try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.prefix(ply))) else { return }
        selected = ply
        board.show(before)
        board.arrows = [BoardArrow(from: item.facts.played.from, to: item.facts.played.to, style: .threat),
                        BoardArrow(from: item.facts.best.from, to: item.facts.best.to, style: .best)]
    }

    public func cardID(_ item: ReviewItem) -> String { "mistake-\(record.id.uuidString)-\(item.ply)" }
    public func hasCard(_ item: ReviewItem) -> Bool { added.contains(cardID(item)) || (store?.hasCard(id: cardID(item)) ?? false) }

    /// "Retry your mistake": the position before the move becomes a puzzle (solution = the better move).
    public func retry(_ item: ReviewItem) {
        guard let before = try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.prefix(item.ply))) else { return }
        _ = try? store?.addCard(id: cardID(item), kind: "mistake", fen: before.fen, solution: [item.facts.best.uci],
                            themes: item.facts.bestMotifs.map(\.kind.rawValue), rating: 0)
        added.insert(cardID(item))
    }
}
