import Foundation

/// The pieces each side has captured, and the material balance (the captured-pieces trays).
/// Derived from the game every time, so takebacks, relaunch and review are right by construction.
public struct CapturedPieces: Equatable, Sendable {
    /// Pieces White has captured (Black's), most valuable first.
    public var byWhite: [PieceKind] = []
    /// Pieces Black has captured (White's), most valuable first.
    public var byBlack: [PieceKind] = []
    /// White's material minus Black's, in pawns (from the board, so promotions count).
    public var balance = 0

    public init(byWhite: [PieceKind] = [], byBlack: [PieceKind] = [], balance: Int = 0) {
        self.byWhite = byWhite; self.byBlack = byBlack; self.balance = balance
    }

    public func taken(by c: PieceColor) -> [PieceKind] { c == .white ? byWhite : byBlack }

    /// Material advantage of `c` (positive) or 0.
    public func advantage(of c: PieceColor) -> Int { max(0, c == .white ? balance : -balance) }

    static let order: [PieceKind] = [.queen, .rook, .bishop, .knight, .pawn]
    static func sorted(_ k: [PieceKind]) -> [PieceKind] { k.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! } }

    /// From the moves for games from the standard start; for a game from a FEN (puzzles) inferred
    /// from the pieces missing from the standard set.
    public static func of(_ game: GameState) -> CapturedPieces {
        let pieces = game.pieces
        let material = { (c: PieceColor) in pieces.values.filter { $0.color == c }.reduce(0) { $0 + $1.kind.value } }
        var out = CapturedPieces(balance: material(.white) - material(.black))
        if game.startFEN == GameState.standardFEN {
            for m in game.moves { if let c = m.captured { if m.piece.color == .white { out.byWhite.append(c.kind) } else { out.byBlack.append(c.kind) } } }
        } else {
            let full: [PieceKind: Int] = [.queen: 1, .rook: 2, .bishop: 2, .knight: 2, .pawn: 8]
            for c in PieceColor.allCases {
                var missing: [PieceKind] = []
                for (k, n) in full {
                    let have = pieces.values.filter { $0 == BoardPiece(k, c) }.count
                    missing += Array(repeating: k, count: max(0, n - have))
                }
                if c == .black { out.byWhite = missing } else { out.byBlack = missing }
            }
        }
        out.byWhite = sorted(out.byWhite); out.byBlack = sorted(out.byBlack)
        return out
    }
}
