import Foundation
import ChessCore

/// A tactical fact found by code (never by the LLM). `side` is who benefits, except for
/// `.hanging` and `.backRankWeakness`, where `side` is the owner of the weakness.
public struct Motif: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case hanging, fork, pin, skewer, discoveredAttack, mateThreat, backRankWeakness, materialChange
    }
    public let kind: Kind
    public let side: PieceColor
    /// Key squares: attacker first, then targets (fork: attacker, targets…; pin/skewer: attacker, front, behind).
    public let squares: [Sq]
    /// Pieces on those squares, same order.
    public let pieces: [PieceKind]
    /// The move behind it (mate threat: the mating move, UCI).
    public let move: String?
    /// The same move in standard SAN (for the text).
    public let san: String?
    /// Material change in pawns (materialChange only).
    public let amount: Int

    public init(_ kind: Kind, side: PieceColor, squares: [Sq] = [], pieces: [PieceKind] = [], move: String? = nil, san: String? = nil, amount: Int = 0) {
        self.kind = kind; self.side = side; self.squares = squares; self.pieces = pieces; self.move = move; self.san = san; self.amount = amount
    }
}

public enum MotifDetector {
    // MARK: Position motifs

    /// Pieces of `color` (not the king) that are attacked and either undefended or attacked by a cheaper piece.
    public static func hanging(_ pieces: [Sq: BoardPiece], color: PieceColor) -> [Motif] {
        let g = Geometry(pieces)
        return pieces.filter { $0.value.color == color && $0.value.kind != .king }.sorted { $0.key < $1.key }.compactMap { sq, p in
            let attackers = g.attackers(of: sq, by: color.opposite)
            guard !attackers.isEmpty else { return nil }
            let cheapest = attackers.map { pieces[$0]!.kind.value == 0 ? 100 : pieces[$0]!.kind.value }.min()!
            let defended = !g.attackers(of: sq, by: color).isEmpty
            guard !defended || cheapest < p.kind.value else { return nil }
            return Motif(.hanging, side: color, squares: [sq], pieces: [p.kind])
        }
    }

    /// Pins and skewers by `color`'s sliders.
    public static func linesOfAttack(_ pieces: [Sq: BoardPiece], by color: PieceColor) -> [Motif] {
        let g = Geometry(pieces)
        var out: [Motif] = []
        for (sq, p) in pieces.sorted(by: { $0.key < $1.key }) where p.color == color {
            for d in g.directions(for: p.kind) {
                let hits = g.lineHits(sq, d)
                guard hits.count == 2, let front = pieces[hits[0]], let behind = pieces[hits[1]],
                      front.color == color.opposite, behind.color == color.opposite else { continue }
                let fv = front.kind == .king ? 100 : front.kind.value, bv = behind.kind == .king ? 100 : behind.kind.value
                // only pins that matter: the pinned piece is not a pawn, or the piece behind is the king
                if bv > fv && front.kind != .king && (front.kind != .pawn || behind.kind == .king) {
                    out.append(Motif(.pin, side: color, squares: [sq, hits[0], hits[1]], pieces: [p.kind, front.kind, behind.kind]))
                } else if fv > bv && behind.kind.value >= 3 {
                    out.append(Motif(.skewer, side: color, squares: [sq, hits[0], hits[1]], pieces: [p.kind, front.kind, behind.kind]))
                }
            }
        }
        return out
    }

    /// A king on its home rank boxed in by its own pieces while the opponent has a rook or queen.
    public static func backRankWeakness(_ pieces: [Sq: BoardPiece], color: PieceColor) -> Motif? {
        guard let (k, _) = pieces.first(where: { $0.value == BoardPiece(.king, color) }) else { return nil }
        let home = color == .white ? 0 : 7, forward = color == .white ? 1 : -1
        guard k.rank == home else { return nil }
        let g = Geometry(pieces)
        let front = (-1...1).compactMap { Geometry.step(k, ($0, forward)) }
        let boxed = front.allSatisfy { s in pieces[s]?.color == color || !g.attackers(of: s, by: color.opposite).isEmpty }
        let heavy = pieces.values.contains { $0.color == color.opposite && ($0.kind == .rook || $0.kind == .queen) }
        return boxed && heavy ? Motif(.backRankWeakness, side: color, squares: [k], pieces: [.king]) : nil
    }

    /// The side not to move threatens mate in one (computed with a "pass" by the side to move).
    public static func mateThreat(in game: GameState) -> Motif? {
        guard !game.inCheck, !game.isOver else { return nil }
        var parts = game.fen.split(separator: " ").map(String.init)
        parts[1] = parts[1] == "w" ? "b" : "w"; parts[3] = "-"
        guard let passed = try? GameState(fen: parts.joined(separator: " ")) else { return nil }
        for u in passed.legalUCIMoves {
            var c = passed
            if let m = try? c.play(uci: u), m.isMate {
                return Motif(.mateThreat, side: passed.sideToMove, squares: [m.from, m.to], pieces: [m.piece.kind], move: u, san: m.san)
            }
        }
        return nil
    }

    // MARK: Motifs created by a move

    /// What a move does: its forks, new pins/skewers, discovered attacks, mate threat, material,
    /// and what it leaves hanging for the mover.
    public static func motifs(of uci: String, in before: GameState) -> [Motif] {
        var after = before
        guard let m = try? after.play(uci: uci) else { return [] }
        let mover = m.piece.color
        let pb = before.pieces, pa = after.pieces
        var out: [Motif] = []

        if let f = fork(after: m, pieces: pa) { out.append(f) }
        let oldLines = Set(linesOfAttack(pb, by: mover))
        out += linesOfAttack(pa, by: mover).filter { !oldLines.contains($0) }
        out += discovered(m, before: pb, after: pa)
        if let t = mateThreat(in: after), t.side == mover { out.append(t) }
        let delta = (Geometry(pa).material(mover) - Geometry(pa).material(mover.opposite))
            - (Geometry(pb).material(mover) - Geometry(pb).material(mover.opposite))
        if delta != 0 { out.append(Motif(.materialChange, side: mover, amount: delta)) }
        out += hanging(pa, color: mover)
        return out
    }

    static func fork(after m: PlayedMove, pieces: [Sq: BoardPiece]) -> Motif? {
        let g = Geometry(pieces)
        guard let p = pieces[m.to] else { return nil }
        let value = p.kind == .king ? 100 : p.kind.value
        let targets = g.attacks(from: m.to).filter { s in
            guard let t = pieces[s], t.color == p.color.opposite, t.kind != .pawn else { return false }
            if t.kind == .king { return true }
            return t.kind.value > value || g.attackers(of: s, by: t.color).isEmpty
        }.sorted()
        guard targets.count >= 2 else { return nil }
        return Motif(.fork, side: p.color, squares: [m.to] + targets, pieces: [p.kind] + targets.map { pieces[$0]!.kind })
    }

    static func discovered(_ m: PlayedMove, before pb: [Sq: BoardPiece], after pa: [Sq: BoardPiece]) -> [Motif] {
        let gb = Geometry(pb), ga = Geometry(pa)
        var out: [Motif] = []
        for (sq, p) in pa.sorted(by: { $0.key < $1.key }) where p.color == m.piece.color && sq != m.to
            && [.bishop, .rook, .queen].contains(p.kind) {
            let was = Set(gb.attacks(from: sq)), now = ga.attacks(from: sq)
            for t in now where !was.contains(t) {
                guard let target = pa[t], target.color != p.color, target.kind == .king || target.kind.value >= 3 else { continue }
                out.append(Motif(.discoveredAttack, side: p.color, squares: [sq, t], pieces: [p.kind, target.kind]))
            }
        }
        return out
    }
}
