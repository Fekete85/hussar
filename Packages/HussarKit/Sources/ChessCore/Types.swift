import Foundation

/// A square index 0…63 (a1 = 0, h1 = 7, a8 = 56). Independent of the rules library.
public struct Sq: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let index: Int
    public init(_ index: Int) { precondition((0..<64).contains(index)); self.index = index }
    public init(file: Int, rank: Int) { self.init(rank * 8 + file) }
    public init?(_ name: String) {
        let c = Array(name.lowercased())
        guard c.count == 2, let f = "abcdefgh".firstIndex(of: c[0]), let r = Int(String(c[1])), (1...8).contains(r) else { return nil }
        self.init(file: "abcdefgh".distance(from: "abcdefgh".startIndex, to: f), rank: r - 1)
    }
    /// 0 = a … 7 = h
    public var file: Int { index % 8 }
    /// 0 = rank 1 … 7 = rank 8
    public var rank: Int { index / 8 }
    public var name: String { "\(Array("abcdefgh")[file])\(rank + 1)" }
    public var isLight: Bool { (file + rank) % 2 == 1 }
    public var description: String { name }
    public static func < (a: Sq, b: Sq) -> Bool { a.index < b.index }
    public static let all: [Sq] = (0..<64).map(Sq.init)
}

public enum PieceColor: String, Codable, Sendable, CaseIterable {
    case white, black
    public var opposite: PieceColor { self == .white ? .black : .white }
}

public enum PieceKind: String, Codable, Sendable, CaseIterable {
    case king, queen, rook, bishop, knight, pawn
    /// Standard (English) SAN letter; empty for pawns.
    public var sanLetter: String {
        switch self { case .king: "K"; case .queen: "Q"; case .rook: "R"; case .bishop: "B"; case .knight: "N"; case .pawn: "" }
    }
    public var value: Int {
        switch self { case .king: 0; case .queen: 9; case .rook: 5; case .bishop, .knight: 3; case .pawn: 1 }
    }
}

public struct BoardPiece: Hashable, Codable, Sendable {
    public let kind: PieceKind
    public let color: PieceColor
    public init(_ kind: PieceKind, _ color: PieceColor) { self.kind = kind; self.color = color }
}

/// The facts about a move that the UI needs to animate it and the app needs to record it.
public struct PlayedMove: Hashable, Codable, Sendable {
    public let uci: String
    public let san: String
    public let piece: BoardPiece
    public let from: Sq
    public let to: Sq
    /// The captured piece and its square (differs from `to` for en passant).
    public let captured: BoardPiece?
    public let capturedSquare: Sq?
    /// For castling: the rook's start and end squares.
    public let rookFrom: Sq?
    public let rookTo: Sq?
    public let promotion: PieceKind?
    public let givesCheck: Bool
    public let isMate: Bool
}

public enum GameOutcome: Hashable, Codable, Sendable {
    case checkmate(winner: PieceColor)
    case stalemate
    case insufficientMaterial
    case fiftyMoves
    case threefold
    case resigned(winner: PieceColor)
    case timeout(winner: PieceColor)
    case drawAgreed
    case aborted

    public var winner: PieceColor? {
        switch self {
        case .checkmate(let w), .resigned(let w), .timeout(let w): w
        default: nil
        }
    }
    /// PGN result string.
    public var pgnResult: String {
        switch winner {
        case .white: "1-0"
        case .black: "0-1"
        case nil: self == .aborted ? "*" : "1/2-1/2"
        }
    }
}
