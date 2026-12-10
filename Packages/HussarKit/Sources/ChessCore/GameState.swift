import Foundation
@preconcurrency import ChessKit

/// A chess game as a value: the start position plus the moves played, with legal-move queries.
///
/// Rules come from chesskit-swift; this type adds UCI/SAN entry points, repetition and outcome
/// detection, and the per-move facts (`PlayedMove`) the UI and the review need.
/// Value semantics: chesskit's `Board` is a struct and its delegate is never set here.
public struct GameState: @unchecked Sendable, Equatable {
    public static let standardFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    public let startFEN: String
    public private(set) var moves: [PlayedMove] = []
    private var board: Board
    private var repetition: [String: Int] = [:]
    /// Outcome detected from the rules (mate, stalemate, draws). Resign/timeout are set by the caller.
    public private(set) var outcome: GameOutcome?

    /// chesskit fills global attack tables lazily on the first `Board.init`, without locking; two
    /// threads doing that at once crash. A `static let` initializer runs exactly once, thread-safely,
    /// so touching it before any `Board` is created makes later (read-only) use safe from any thread.
    private static let attackTables: Void = { _ = Board() }()

    public init(fen: String = GameState.standardFEN) throws {
        _ = Self.attackTables
        guard let position = Position(fen: fen) else { throw ChessError.invalidFEN(fen) }
        startFEN = fen
        board = Board(position: position)
        repetition[Self.repetitionKey(position.fen)] = 1
    }

    /// Rebuilds a game from its start position and UCI moves.
    public init(fen: String = GameState.standardFEN, uciMoves: [String]) throws {
        try self.init(fen: fen)
        for uci in uciMoves { try play(uci: uci) }
    }

    public static func == (a: GameState, b: GameState) -> Bool {
        a.startFEN == b.startFEN && a.moves == b.moves && a.outcome == b.outcome
    }

    // MARK: Queries

    public var fen: String { board.position.fen }
    public var sideToMove: PieceColor { board.position.sideToMove == .white ? .white : .black }
    public var uciMoves: [String] { moves.map(\.uci) }
    public var sanMoves: [String] { moves.map(\.san) }
    public var isOver: Bool { outcome != nil }
    public var lastMove: PlayedMove? { moves.last }
    /// Whether the side to move is in check.
    public var inCheck: Bool { lastMove?.givesCheck ?? Self.fenSideInCheck(board) }
    public var fullmoveNumber: Int { board.position.clock.fullmoves }

    public func piece(at sq: Sq) -> BoardPiece? {
        board.position.piece(at: Square(rawValue: sq.index)!).map(Self.convert)
    }

    /// All pieces on the board.
    public var pieces: [Sq: BoardPiece] {
        Dictionary(uniqueKeysWithValues: board.position.pieces.map { (Sq($0.square.rawValue), Self.convert($0)) })
    }

    /// Legal destination squares for the piece on `from` (empty if it is not that side's turn).
    public func legalTargets(from: Sq) -> [Sq] {
        guard !isOver, let p = piece(at: from), p.color == sideToMove else { return [] }
        return board.legalMoves(forPieceAt: Square(rawValue: from.index)!).map { Sq($0.rawValue) }
    }

    /// Every legal move of the side to move, in UCI (promotions expanded to q, r, b, n).
    public var legalUCIMoves: [String] {
        guard !isOver else { return [] }
        var out: [String] = []
        for (sq, p) in pieces where p.color == sideToMove {
            for t in legalTargets(from: sq) {
                if isPromotion(from: sq, to: t) {
                    out += ["q", "r", "b", "n"].map { sq.name + t.name + $0 }
                } else {
                    out.append(sq.name + t.name)
                }
            }
        }
        return out.sorted()
    }

    public func isPromotion(from: Sq, to: Sq) -> Bool {
        guard let p = piece(at: from), p.kind == .pawn else { return false }
        return (p.color == .white && to.rank == 7) || (p.color == .black && to.rank == 0)
    }

    // MARK: Playing

    @discardableResult
    public mutating func play(from: Sq, to: Sq, promotion: PieceKind? = nil) throws -> PlayedMove {
        guard !isOver else { throw ChessError.gameOver }
        guard let mover = piece(at: from), mover.color == sideToMove else { throw ChessError.illegalMove("\(from)\(to)") }
        let needsPromotion = isPromotion(from: from, to: to)
        if needsPromotion, promotion == nil || promotion == .king || promotion == .pawn {
            throw ChessError.promotionRequired
        }
        let s = Square(rawValue: from.index)!, e = Square(rawValue: to.index)!
        guard board.canMove(pieceAt: s, to: e) else { throw ChessError.illegalMove("\(from)\(to)") }
        guard var move = board.move(pieceAt: s, to: e) else { throw ChessError.illegalMove("\(from)\(to)") }
        if needsPromotion, let kind = promotion {
            move = board.completePromotion(of: move, to: Self.kitKind(kind))
        }
        let san = move.san
        var captured: BoardPiece?, capturedSquare: Sq?, rookFrom: Sq?, rookTo: Sq?
        switch move.result {
        case .capture(let piece):
            captured = Self.convert(piece); capturedSquare = Sq(piece.square.rawValue)
        case .castle(let castling):
            rookFrom = Sq(castling.rookStart.rawValue); rookTo = Sq(castling.rookEnd.rawValue)
        case .move:
            break
        }
        let uci = from.name + to.name + (needsPromotion ? Self.uciLetter(promotion!) : "")
        let played = PlayedMove(uci: uci, san: san, piece: mover, from: from, to: to,
                                captured: captured, capturedSquare: capturedSquare,
                                rookFrom: rookFrom, rookTo: rookTo,
                                promotion: needsPromotion ? promotion : nil,
                                givesCheck: san.hasSuffix("+") || san.hasSuffix("#"), isMate: san.hasSuffix("#"))
        moves.append(played)
        let key = Self.repetitionKey(board.position.fen)
        repetition[key, default: 0] += 1
        outcome = detectOutcome(lastSAN: san, mover: mover.color, repetitions: repetition[key]!)
        return played
    }

    @discardableResult
    public mutating func play(uci: String) throws -> PlayedMove {
        let u = uci.lowercased()
        guard u.count == 4 || u.count == 5, let f = Sq(String(u.prefix(2))), let t = Sq(String(u.dropFirst(2).prefix(2))) else {
            throw ChessError.illegalMove(uci)
        }
        let promo: PieceKind? = u.count == 5 ? ["q": .queen, "r": .rook, "b": .bishop, "n": .knight][u.last!] : nil
        if u.count == 5, promo == nil { throw ChessError.illegalMove(uci) }
        return try play(from: f, to: t, promotion: promo)
    }

    /// Plays a move in standard (English-letter) SAN.
    @discardableResult
    public mutating func play(san: String) throws -> PlayedMove {
        try play(uci: try uci(forSAN: san))
    }

    /// Converts standard SAN to UCI in the current position, without playing it.
    public func uci(forSAN san: String) throws -> String {
        let clean = san.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "0-0-0", with: "O-O-O")
            .replacingOccurrences(of: "0-0", with: "O-O").trimmingCharacters(in: CharacterSet(charactersIn: "!?"))
        // Our own matching over legal moves (robust to missing/extra check marks).
        let strip: (String) -> String = { $0.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "#", with: "") }
        let target = strip(clean)
        for u in legalUCIMoves {
            var copy = self
            if let m = try? copy.play(uci: u), strip(m.san) == target { return u }
        }
        throw ChessError.illegalMove(san)
    }

    /// Records a non-rules ending (resignation, timeout, agreed draw, abort).
    public mutating func end(_ outcome: GameOutcome) { self.outcome = outcome }

    /// Takes back the last `count` plies.
    public mutating func takeBack(_ count: Int = 1) throws {
        let keep = Array(uciMoves.dropLast(min(count, moves.count)))
        self = try GameState(fen: startFEN, uciMoves: keep)
    }

    // MARK: Private

    private func detectOutcome(lastSAN: String, mover: PieceColor, repetitions: Int) -> GameOutcome? {
        if lastSAN.hasSuffix("#") { return .checkmate(winner: mover) }
        if legalUCIMovesIgnoringOutcome.isEmpty { return .stalemate }
        if board.position.hasInsufficientMaterial { return .insufficientMaterial }
        if board.position.clock.halfmoves >= 100 { return .fiftyMoves }
        if repetitions >= 3 { return .threefold }
        return nil
    }

    private var legalUCIMovesIgnoringOutcome: [String] {
        var copy = self; copy.outcome = nil; return copy.legalUCIMoves
    }

    static func repetitionKey(_ fen: String) -> String { fen.split(separator: " ").prefix(4).joined(separator: " ") }

    static func convert(_ p: Piece) -> BoardPiece {
        BoardPiece(PieceKind(rawValue: kindName(p.kind))!, p.color == .white ? .white : .black)
    }

    private static func kindName(_ k: Piece.Kind) -> String {
        switch k { case .king: "king"; case .queen: "queen"; case .rook: "rook"; case .bishop: "bishop"; case .knight: "knight"; case .pawn: "pawn" }
    }

    static func kitKind(_ k: PieceKind) -> Piece.Kind {
        switch k { case .king: .king; case .queen: .queen; case .rook: .rook; case .bishop: .bishop; case .knight: .knight; case .pawn: .pawn }
    }

    static func uciLetter(_ k: PieceKind) -> String {
        switch k { case .queen: "q"; case .rook: "r"; case .bishop: "b"; case .knight: "n"; default: "" }
    }

    /// Check detection for a position loaded from FEN (no last move to read it from).
    private static func fenSideInCheck(_ board: Board) -> Bool {
        let pos = board.position
        guard let king = pos.pieces.first(where: { $0.kind == .king && $0.color == pos.sideToMove }) else { return false }
        // chesskit never generates a king capture, so put a queen where the king stands and ask
        // whether the opponent (now to move) can capture it.
        var parts = pos.fen.split(separator: " ").map(String.init)
        let kingLetter: Character = pos.sideToMove == .white ? "K" : "k"
        parts[0] = String(parts[0].map { $0 == kingLetter ? (kingLetter == "K" ? "Q" : "q") : $0 })
        parts[1] = parts[1] == "w" ? "b" : "w"
        parts[2] = "-"; parts[3] = "-"
        guard let flipped = Position(fen: parts.joined(separator: " ")) else { return false }
        let b = Board(position: flipped)
        return flipped.pieces.contains { $0.color != pos.sideToMove && b.canMove(pieceAt: $0.square, to: king.square) }
    }
}

public enum ChessError: Error, Equatable {
    case invalidFEN(String)
    case illegalMove(String)
    case promotionRequired
    case gameOver
    case invalidPGN(String)
}
