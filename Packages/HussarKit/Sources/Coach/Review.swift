import Foundation
import ChessCore
import Engine

/// One reviewed move of the player.
public struct ReviewItem: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { ply }
    /// Index of the move in the game (0 = first move).
    public let ply: Int
    public let expectedBefore: Double
    public let expectedAfter: Double
    public var drop: Double { max(0, expectedBefore - expectedAfter) }
    public let facts: FactSet
}

/// Finds the player's inaccuracies, mistakes and blunders by expected-score drop (Stockfish WDL).
public enum Review {
    /// Analyses every position once and classifies the moves of `player` (both sides if nil).
    public static func run(_ game: GameState, player: PieceColor?, engine: StockfishEngine, depth: Int = 13,
                           progress: @Sendable (Double) -> Void = { _ in }) async throws -> [ReviewItem] {
        let n = game.moves.count
        guard n > 0 else { return [] }
        var positions: [GameState] = [try GameState(fen: game.startFEN)]
        for u in game.uciMoves { var next = positions.last!; try next.play(uci: u); positions.append(next) }
        // expected score for the side to move in each position, and the best line
        var expected: [Double] = [], lines: [[String]] = []
        for (i, pos) in positions.enumerated() {
            if let o = pos.outcome {
                expected.append(o.winner == nil ? 0.5 : (o.winner == pos.sideToMove ? 1 : 0)); lines.append([])
            } else {
                let a = try await engine.analyse(pos, depth: depth)
                expected.append(a.best?.expectedScore ?? 0.5); lines.append(a.best?.pv ?? [])
            }
            progress(Double(i + 1) / Double(positions.count))
        }
        var items: [ReviewItem] = []
        for i in 0..<n {
            let mover = positions[i].sideToMove
            guard player == nil || player == mover else { continue }
            let played = game.uciMoves[i]
            guard let best = lines[i].first, best != played else { continue }
            let before = expected[i], after = 1 - expected[i + 1]
            guard let sev = Severity.from(drop: before - after) else { continue }
            guard let facts = FactSet.build(before: positions[i], played: played, best: best, reply: lines[i + 1].first, severity: sev) else { continue }
            items.append(ReviewItem(ply: i, expectedBefore: before, expectedAfter: after, facts: facts))
        }
        return items
    }

    /// The order the coach explains them in: biggest drop first.
    public static func ranked(_ items: [ReviewItem]) -> [ReviewItem] {
        items.sorted { $0.drop != $1.drop ? $0.drop > $1.drop : $0.ply < $1.ply }
    }
}
