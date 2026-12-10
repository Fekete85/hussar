import Foundation
import ChessCore

/// A move as a fact: who moved what from where to where, and what it captured.
public struct MoveFact: Codable, Sendable, Equatable {
    public let uci: String
    public let san: String
    public let piece: PieceKind
    public let color: PieceColor
    public let from: Sq
    public let to: Sq
    public let captured: PieceKind?
    public let capturedSquare: Sq?
    public let givesCheck: Bool
    public let isMate: Bool

    init(_ m: PlayedMove) {
        uci = m.uci; san = m.san; piece = m.piece.kind; color = m.piece.color; from = m.from; to = m.to
        captured = m.captured?.kind; capturedSquare = m.capturedSquare; givesCheck = m.givesCheck; isMate = m.isMate
    }
}

public enum Severity: String, Codable, Sendable, Comparable {
    case inaccuracy, mistake, blunder
    var rank: Int { switch self { case .inaccuracy: 1; case .mistake: 2; case .blunder: 3 } }
    public static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
    public static func from(drop: Double) -> Severity? {
        drop >= 0.30 ? .blunder : drop >= 0.20 ? .mistake : drop >= 0.10 ? .inaccuracy : nil
    }
}

/// Everything the coach may say about one mistake – computed by code from Stockfish and the
/// motif detector (ADR-0003). The LLM only puts this into words; the validator checks against it.
public struct FactSet: Codable, Sendable, Equatable {
    public let player: PieceColor
    public let severity: Severity
    public let played: MoveFact
    public let best: MoveFact
    /// The opponent's best answer to the played move.
    public let reply: MoveFact?
    /// Motifs of the best move (for the player).
    public let bestMotifs: [Motif]
    /// What the played move left: the player's hanging pieces and the opponent's chances after the reply.
    public let playedMotifs: [Motif]
    public let replyMotifs: [Motif]
    /// Pieces on the squares the facts talk about, on every board involved (for ownership checks).
    public let pieces: [PieceOnSquare]

    public struct PieceOnSquare: Codable, Sendable, Hashable {
        public let piece: PieceKind
        public let color: PieceColor
        public let square: Sq
        /// Only on the board after the (not played) best move.
        public var hypothetical = false
        public init(piece: PieceKind, color: PieceColor, square: Sq, hypothetical: Bool = false) {
            self.piece = piece; self.color = color; self.square = square; self.hypothetical = hypothetical
        }
    }

    /// Builds the facts for the player's move `played` in `before`, given the engine's best move
    /// and the best reply to the played move.
    public static func build(before: GameState, played: String, best: String, reply: String?, severity: Severity) -> FactSet? {
        var afterPlayed = before, afterBest = before
        guard let pm = try? afterPlayed.play(uci: played), let bm = try? afterBest.play(uci: best) else { return nil }
        var afterReply = afterPlayed
        let rm = reply.flatMap { try? afterReply.play(uci: $0) }
        let player = pm.piece.color
        let bestMotifs = MotifDetector.motifs(of: best, in: before).filter { $0.side == player && $0.kind != .hanging }
        let playedMotifs = MotifDetector.hanging(afterPlayed.pieces, color: player)
            + (MotifDetector.mateThreat(in: afterPlayed).map { [$0] } ?? [])
        let replyMotifs = reply.map { MotifDetector.motifs(of: $0, in: afterPlayed).filter { $0.side == player.opposite && $0.kind != .hanging } } ?? []

        var squares = Set([pm.from, pm.to, bm.from, bm.to])
        if let rm { squares.formUnion([rm.from, rm.to]) }
        for m in bestMotifs + playedMotifs + replyMotifs { squares.formUnion(m.squares) }
        [pm.capturedSquare, bm.capturedSquare, rm?.capturedSquare].compactMap { $0 }.forEach { squares.insert($0) }
        var onSquares = Set<PieceOnSquare>()
        for (board, hypothetical) in [(before.pieces, false), (afterPlayed.pieces, false), (afterReply.pieces, false), (afterBest.pieces, true)] {
            for s in squares { if let p = board[s] { onSquares.insert(PieceOnSquare(piece: p.kind, color: p.color, square: s, hypothetical: hypothetical)) } }
        }
        // a piece seen on a real board is not hypothetical
        let real = Set(onSquares.filter { !$0.hypothetical }.map { "\($0.piece)\($0.color)\($0.square)" })
        onSquares = Set(onSquares.filter { !$0.hypothetical || !real.contains("\($0.piece)\($0.color)\($0.square)") })
        return FactSet(player: player, severity: severity, played: MoveFact(pm), best: MoveFact(bm), reply: rm.map(MoveFact.init),
                       bestMotifs: bestMotifs, playedMotifs: playedMotifs, replyMotifs: replyMotifs,
                       pieces: onSquares.sorted { ($0.square, $0.piece.rawValue) < ($1.square, $1.piece.rawValue) })
    }

    /// Squares the text may mention.
    public var squares: Set<Sq> { Set(pieces.map(\.square) + [played.from, played.to, best.from, best.to] + [reply?.from, reply?.to].compactMap { $0 }) }
    /// SAN moves the text may mention (standard notation).
    public var sanMoves: Set<String> {
        var s: Set<String> = [played.san, best.san]
        if let r = reply { s.insert(r.san) }
        for m in bestMotifs + playedMotifs + replyMotifs where m.kind == .mateThreat { if let san = m.san { s.insert(san) } }
        return s
    }
}
