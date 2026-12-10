import Foundation
import ChessCore
import Engine

/// Facts about the current position of a local game: for coach chat answers and the
/// "Where was I?" recap. Built by code; the LLM only words them.
public struct PositionFacts: GroundingFacts, Codable, Sendable, Equatable {
    public let player: PieceColor
    public let playerToMove: Bool
    public let lastMoves: [MoveFact]
    public let best: MoveFact?
    public let bestMotifs: [Motif]
    /// The player's weaknesses now: hanging pieces, the opponent's mate threat.
    public let dangers: [Motif]
    /// Material balance in pawns, from the player's point of view.
    public let materialBalance: Int
    /// The owner's latest note ("my plan: …").
    public let note: String?
    public let pieces: [FactSet.PieceOnSquare]

    public var moveFacts: [MoveFact] { lastMoves + [best].compactMap { $0 } }
    public var squares: Set<Sq> { Set(pieces.map(\.square) + moveFacts.flatMap { [$0.from, $0.to] }) }
    public var sanMoves: Set<String> {
        Set(moveFacts.map(\.san) + (bestMotifs + dangers).compactMap(\.san))
    }

    public static func build(game: GameState, player: PieceColor, bestMove: String?, note: String?) -> PositionFacts {
        var replay = (try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.dropLast(3)))) ?? game
        var last: [MoveFact] = []
        for u in game.uciMoves.suffix(3) { if let m = try? replay.play(uci: u) { last.append(MoveFact(m)) } }
        var best: MoveFact?, bestMotifs: [Motif] = []
        if let b = bestMove, game.sideToMove == player {
            var c = game
            if let m = try? c.play(uci: b) { best = MoveFact(m); bestMotifs = MotifDetector.motifs(of: b, in: game).filter { $0.side == player && $0.kind != .hanging } }
        }
        var dangers = MotifDetector.hanging(game.pieces, color: player)
        if game.sideToMove == player, let t = MotifDetector.mateThreat(in: game) { dangers.append(t) }
        let geo = Geometry(game.pieces)
        var squares = Set(last.flatMap { [$0.from, $0.to] } + [best?.from, best?.to].compactMap { $0 })
        for m in bestMotifs + dangers { squares.formUnion(m.squares) }
        let pieces = squares.compactMap { s in game.pieces[s].map { FactSet.PieceOnSquare(piece: $0.kind, color: $0.color, square: s) } }
        return PositionFacts(player: player, playerToMove: game.sideToMove == player, lastMoves: last, best: best, bestMotifs: bestMotifs,
                             dangers: dangers, materialBalance: geo.material(player) - geo.material(player.opposite), note: note,
                             pieces: pieces.sorted { $0.square < $1.square })
    }
}
