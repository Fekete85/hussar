import Foundation
import ChessCore

/// One thing a move does, found by code (never by the LLM). Squares and pieces are those of the
/// boards before and after the move.
public enum Aim: Codable, Sendable, Equatable {
    case mate
    case check
    case escapeCheck
    case capture(PieceKind, Sq, trade: Bool)
    case promote(PieceKind)
    /// The mover threatens mate next move with this move.
    case threatenMate(san: String, piece: PieceKind, from: Sq, to: Sq)
    /// Attacks two or more pieces at once (targets).
    case fork([PieceKind], [Sq])
    case pin(PieceKind, Sq, behind: PieceKind, Sq)
    case skewer(PieceKind, Sq, behind: PieceKind, Sq)
    /// Uncovers an attack of a line piece (`by`) on a target.
    case discovered(by: PieceKind, Sq, target: PieceKind, Sq)
    /// Threatens to win a piece (attacked and undefended, or attacked by a cheaper piece).
    case attack(PieceKind, Sq)
    /// Stops the opponent's mate threat (the mating move it prevents).
    case stopMate(san: String, piece: PieceKind, from: Sq, to: Sq)
    /// The moved piece was in danger and is safe on its new square.
    case rescue(PieceKind)
    /// Another own piece was in danger and is protected now.
    case defend(PieceKind, Sq)
    case castle(kingside: Bool)
    case develop(PieceKind)
    case openFile(PieceKind, open: Bool)
    case passedPawn(Sq)
    /// Central squares (d4 e4 d5 e5) the move occupies or newly attacks.
    case centre([Sq])
    /// The mover's next move in the engine line, which this move makes possible.
    case prepares(MoveFact)
    /// A quiet move that leaves nothing en prise.
    case safe
    /// Last resort: where the piece goes.
    case moves(PieceKind, Sq)

    /// Importance (higher first).
    var weight: Int {
        switch self {
        case .mate: 100
        case .capture(_, _, let trade): trade ? 40 : 90
        case .promote: 88
        case .threatenMate: 85
        case .fork: 80
        case .pin, .skewer, .discovered: 75
        case .attack: 70
        case .stopMate: 68
        case .rescue: 66
        case .defend: 64
        case .check: 50
        case .escapeCheck: 45
        case .castle: 38
        case .develop: 36
        case .openFile: 34
        case .passedPawn: 32
        case .centre: 30
        case .prepares: 20
        case .safe: 10
        case .moves: 0
        }
    }

    /// Squares this aim names.
    var squares: [Sq] {
        switch self {
        case .capture(_, let s, _), .attack(_, let s), .defend(_, let s), .passedPawn(let s), .moves(_, let s): [s]
        case .threatenMate(_, _, let f, let t), .stopMate(_, _, let f, let t): [f, t]
        case .fork(_, let s), .centre(let s): s
        case .pin(_, let a, _, let b), .skewer(_, let a, _, let b), .discovered(_, let a, _, let b): [a, b]
        case .prepares(let m): [m.from, m.to]
        default: []
        }
    }

    /// SAN moves this aim names (standard SAN).
    var sanMoves: [String] {
        switch self {
        case .threatenMate(let san, _, _, _), .stopMate(let san, _, _, _): [san]
        case .prepares(let m): [m.san]
        default: []
        }
    }
}

/// What one move does: its aims, most important first.
public struct MovePurpose: Codable, Sendable, Equatable {
    public let move: MoveFact
    public let aims: [Aim]

    public var headline: Aim { aims.first ?? .moves(move.piece, move.to) }

    /// The purpose of `line[0]` played in `before`. The rest of `line` (the engine's
    /// continuation) only supplies `.prepares` for quiet moves.
    public static func of(_ line: [String], in before: GameState) -> MovePurpose? {
        guard let uci = line.first else { return nil }
        var after = before
        guard let m = try? after.play(uci: uci) else { return nil }
        let mover = m.piece.color, opp = mover.opposite
        let pb = before.pieces, pa = after.pieces
        let ga = Geometry(pa)
        var aims: [Aim] = []

        if m.isMate { return MovePurpose(move: MoveFact(m), aims: [.mate]) }
        if let c = m.captured, let s = m.capturedSquare {
            let recapture = !ga.attackers(of: m.to, by: opp).isEmpty
            aims.append(.capture(c.kind, s, trade: recapture && c.kind.value == m.piece.kind.value))
        }
        if let p = m.promotion { aims.append(.promote(p)) }

        let motifs = MotifDetector.motifs(of: uci, in: before)
        var forked = Set<Sq>()
        for mo in motifs where mo.side == mover {
            switch mo.kind {
            case .mateThreat:
                if let san = mo.san, mo.squares.count == 2, let k = mo.pieces.first {
                    aims.append(.threatenMate(san: san, piece: k, from: mo.squares[0], to: mo.squares[1]))
                }
            case .fork:
                aims.append(.fork(Array(mo.pieces.dropFirst()), Array(mo.squares.dropFirst())))
                forked.formUnion(mo.squares.dropFirst())
            case .pin: aims.append(.pin(mo.pieces[1], mo.squares[1], behind: mo.pieces[2], mo.squares[2]))
            case .skewer: aims.append(.skewer(mo.pieces[1], mo.squares[1], behind: mo.pieces[2], mo.squares[2]))
            case .discoveredAttack: aims.append(.discovered(by: mo.pieces[0], mo.squares[0], target: mo.pieces[1], mo.squares[1]))
            default: break
            }
        }
        // new targets: the opponent's pieces in danger now that were not before
        let hangingBefore = Set(MotifDetector.hanging(pb, color: opp).flatMap(\.squares))
        for h in MotifDetector.hanging(pa, color: opp) {
            guard let s = h.squares.first, !hangingBefore.contains(s), !forked.contains(s), let k = h.pieces.first else { continue }
            aims.append(.attack(k, s))
        }
        // the opponent's threats before the move that it stops
        if let t = MotifDetector.mateThreat(in: before), t.side == opp, !Self.hasMateInOne(after), let san = t.san,
           t.squares.count == 2, let k = t.pieces.first {
            aims.append(.stopMate(san: san, piece: k, from: t.squares[0], to: t.squares[1]))
        }
        let ownBefore = MotifDetector.hanging(pb, color: mover)
        let ownAfter = Set(MotifDetector.hanging(pa, color: mover).flatMap(\.squares))
        for h in ownBefore {
            guard let s = h.squares.first, let k = h.pieces.first else { continue }
            if s == m.from { if !ownAfter.contains(m.to) && m.captured == nil { aims.append(.rescue(k)) } }
            else if !ownAfter.contains(s), pa[s]?.color == mover, m.capturedSquare == nil { aims.append(.defend(k, s)) }
        }
        if m.givesCheck { aims.append(.check) }
        if before.inCheck { aims.append(.escapeCheck) }
        if m.rookFrom != nil { aims.append(.castle(kingside: m.to.file == 6)) }
        let home = mover == .white ? 0 : 7
        if (m.piece.kind == .knight && [1, 6].contains(m.from.file) || m.piece.kind == .bishop && [2, 5].contains(m.from.file)) && m.from.rank == home {
            aims.append(.develop(m.piece.kind))
        }
        if (m.piece.kind == .rook || m.piece.kind == .queen) && m.from.file != m.to.file && m.rookFrom == nil {
            let pawns = pa.filter { $0.key.file == m.to.file && $0.value.kind == .pawn }
            if !pawns.values.contains(where: { $0.color == mover }) { aims.append(.openFile(m.piece.kind, open: pawns.isEmpty)) }
        }
        let passedBefore = Set(Self.passedPawns(pb, mover))
        if let p = Self.passedPawns(pa, mover).first(where: { !passedBefore.contains($0) }) { aims.append(.passedPawn(p)) }
        let central = [Sq("d4")!, Sq("e4")!, Sq("d5")!, Sq("e5")!]
        if [.pawn, .knight, .bishop].contains(m.piece.kind) {
            let before = Set(Geometry(pb).attacks(from: m.from)), now = ga.attacks(from: m.to)
            var c = central.filter { now.contains($0) && !before.contains($0) }
            if central.contains(m.to) && m.piece.kind == .pawn { c.insert(m.to, at: 0) }
            if !c.isEmpty { aims.append(.centre(c)) }
        }
        // what it prepares: the mover's next move in the engine line
        if !m.givesCheck, line.count >= 3 {
            var c = after
            if (try? c.play(uci: line[1])) != nil, let next = try? c.play(uci: line[2]), next.piece.color == mover {
                aims.append(.prepares(MoveFact(next)))
            }
        }
        if aims.isEmpty && ownAfter.isEmpty && !Self.hasMateInOne(after) { aims.append(.safe) }
        if aims.isEmpty { aims.append(.moves(m.piece.kind, m.to)) }
        // stable sort by importance
        let sorted = aims.enumerated().sorted { a, b in a.element.weight != b.element.weight ? a.element.weight > b.element.weight : a.offset < b.offset }
        return MovePurpose(move: MoveFact(m), aims: sorted.map(\.element))
    }

    /// The side to move can mate at once.
    static func hasMateInOne(_ g: GameState) -> Bool {
        guard !g.isOver else { return false }
        return g.legalUCIMoves.contains { u in var c = g; return (try? c.play(uci: u))?.isMate == true }
    }

    /// Passed pawns of `color`: no opposing pawn ahead on its own or a neighbouring file.
    static func passedPawns(_ pieces: [Sq: BoardPiece], _ color: PieceColor) -> [Sq] {
        let theirs = pieces.filter { $0.value == BoardPiece(.pawn, color.opposite) }.map(\.key)
        return pieces.filter { $0.value == BoardPiece(.pawn, color) }.map(\.key).filter { p in
            !theirs.contains { t in abs(t.file - p.file) <= 1 && (color == .white ? t.rank > p.rank : t.rank < p.rank) }
        }.sorted()
    }
}

// MARK: - Grounding for the new fact types

/// The squares, moves and pieces a text may mention, collected from several boards.
public struct Ground: Codable, Sendable, Equatable {
    public var squares: Set<Sq> = []
    public var sanMoves: Set<String> = []
    public var pieces: [FactSet.PieceOnSquare] = []
    public var moveFacts: [MoveFact] = []
}

struct GroundBuilder {
    private var boards: [([Sq: BoardPiece], Bool)] = []
    private var squares = Set<Sq>()
    private var sans = Set<String>()
    private var moves: [MoveFact] = []

    mutating func board(_ g: GameState, hypothetical: Bool) { boards.append((g.pieces, hypothetical)) }
    mutating func move(_ m: MoveFact) {
        moves.append(m); sans.insert(m.san); squares.formUnion([m.from, m.to])
        if let c = m.capturedSquare { squares.insert(c) }
    }
    mutating func purpose(_ p: MovePurpose) {
        move(p.move)
        for a in p.aims { squares.formUnion(a.squares); sans.formUnion(a.sanMoves) }
        for case .prepares(let m) in p.aims { moves.append(m) }
        for case .threatenMate(let san, let k, let f, let t) in p.aims { moves.append(Self.fact(san, k, p.move.color, f, t)) }
        for case .stopMate(let san, let k, let f, let t) in p.aims { moves.append(Self.fact(san, k, p.move.color.opposite, f, t)) }
    }

    static func fact(_ san: String, _ k: PieceKind, _ c: PieceColor, _ f: Sq, _ t: Sq) -> MoveFact {
        MoveFact(uci: f.name + t.name, san: san, piece: k, color: c, from: f, to: t)
    }

    func build() -> Ground {
        var on = Set<FactSet.PieceOnSquare>()
        for (b, hyp) in boards { for s in squares { if let p = b[s] { on.insert(.init(piece: p.kind, color: p.color, square: s, hypothetical: hyp)) } } }
        let real = Set(on.filter { !$0.hypothetical }.map { "\($0.piece)\($0.color)\($0.square)" })
        on = on.filter { !$0.hypothetical || !real.contains("\($0.piece)\($0.color)\($0.square)") }
        return Ground(squares: squares.union(on.map(\.square)), sanMoves: sans,
                      pieces: on.sorted { ($0.square, $0.piece.rawValue, $0.color.rawValue) < ($1.square, $1.piece.rawValue, $1.color.rawValue) },
                      moveFacts: moves)
    }
}

public protocol GroundedFacts: GroundingFacts {
    var ground: Ground { get }
}

extension GroundedFacts {
    public var squares: Set<Sq> { ground.squares }
    public var sanMoves: Set<String> { ground.sanMoves }
    public var pieces: [FactSet.PieceOnSquare] { ground.pieces }
    public var moveFacts: [MoveFact] { ground.moveFacts }
}

extension MoveFact {
    init(uci: String, san: String, piece: PieceKind, color: PieceColor, from: Sq, to: Sq) {
        self.uci = uci; self.san = san; self.piece = piece; self.color = color; self.from = from; self.to = to
        captured = nil; capturedSquare = nil; givesCheck = san.contains("+") || san.contains("#"); isMate = san.contains("#")
    }
}
