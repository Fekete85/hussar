import Foundation
import ChessCore

/// Attack geometry on a piece map (pseudo-legal: pins are ignored, as a human sees "attacks").
public struct Geometry: Sendable {
    public let pieces: [Sq: BoardPiece]
    public init(_ pieces: [Sq: BoardPiece]) { self.pieces = pieces }

    static let rookDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    static let bishopDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
    static let knightJumps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    static let kingSteps = rookDirs + bishopDirs

    static func step(_ s: Sq, _ d: (Int, Int)) -> Sq? {
        let f = s.file + d.0, r = s.rank + d.1
        return (0..<8).contains(f) && (0..<8).contains(r) ? Sq(file: f, rank: r) : nil
    }

    /// Squares attacked by the piece standing on `from`.
    public func attacks(from: Sq) -> [Sq] {
        guard let p = pieces[from] else { return [] }
        switch p.kind {
        case .pawn:
            let dr = p.color == .white ? 1 : -1
            return [(-1, dr), (1, dr)].compactMap { Self.step(from, $0) }
        case .knight: return Self.knightJumps.compactMap { Self.step(from, $0) }
        case .king: return Self.kingSteps.compactMap { Self.step(from, $0) }
        case .bishop: return rays(from, Self.bishopDirs)
        case .rook: return rays(from, Self.rookDirs)
        case .queen: return rays(from, Self.rookDirs + Self.bishopDirs)
        }
    }

    func rays(_ from: Sq, _ dirs: [(Int, Int)]) -> [Sq] {
        var out: [Sq] = []
        for d in dirs {
            var s = from
            while let n = Self.step(s, d) { out.append(n); if pieces[n] != nil { break }; s = n }
        }
        return out
    }

    /// Squares of `color`'s pieces that attack `target`.
    public func attackers(of target: Sq, by color: PieceColor) -> [Sq] {
        pieces.filter { $0.value.color == color && attacks(from: $0.key).contains(target) }.map(\.key).sorted()
    }

    /// Material in pawns (king = 0).
    public func material(_ color: PieceColor) -> Int {
        pieces.values.filter { $0.color == color }.reduce(0) { $0 + $1.kind.value }
    }

    /// The first two pieces met along a line from `from` in direction `d`.
    func lineHits(_ from: Sq, _ d: (Int, Int)) -> [Sq] {
        var hits: [Sq] = [], s = from
        while let n = Self.step(s, d), hits.count < 2 { if pieces[n] != nil { hits.append(n) }; s = n }
        return hits
    }

    func directions(for kind: PieceKind) -> [(Int, Int)] {
        switch kind { case .bishop: Self.bishopDirs; case .rook: Self.rookDirs; case .queen: Self.rookDirs + Self.bishopDirs; default: [] }
    }
}
