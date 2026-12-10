import Foundation
import ChessCore
import Engine

/// A Learn-mode hint, revealed in three tiers (GOAL §4):
/// 1. what kind of chance there is, 2. which piece, 3. the move with an arrow.
public struct Hint: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case mate, winMaterial, check, defend, goodMove }
    public let kind: Kind
    public let piece: PieceKind
    public let from: Sq
    public let to: Sq
    public let uci: String
    public let san: String
    public var tier: Int = 1

    /// Builds the hint from an engine analysis of the owner's position (facts from code, no LLM).
    public static func make(game: GameState, analysis: EngineAnalysis) -> Hint? {
        guard let best = analysis.best, let uci = best.pv.first ?? analysis.bestMove,
              let from = Sq(String(uci.prefix(2))), let to = Sq(String(uci.dropFirst(2).prefix(2))),
              let piece = game.piece(at: from) else { return nil }
        var copy = game
        guard let played = try? copy.play(uci: uci) else { return nil }
        let kind: Kind
        if case .mate(let n) = best.score, n > 0, n <= 3 { kind = .mate }
        else if let captured = played.captured, captured.kind != .pawn || best.score.centipawns > 150 { kind = .winMaterial }
        else if played.givesCheck { kind = .check }
        else if best.score.centipawns < -50 { kind = .defend }
        else { kind = .goodMove }
        return Hint(kind: kind, piece: piece.kind, from: from, to: to, uci: uci, san: played.san)
    }
}
