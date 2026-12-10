import Foundation

/// What a game is, independent of storage: used by persistence and to rebuild a `GameState`.
public enum GameMode: String, Codable, Sendable, CaseIterable {
    case learn, practice, analysis, lichess
    /// Assistance (hints, coach, engine) is never available in online games.
    public var allowsAssistance: Bool { self == .learn || self == .analysis }
}

public struct GameRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var mode: GameMode
    public var startFEN: String
    public var uciMoves: [String]
    /// The colour the owner plays.
    public var playerColor: PieceColor
    public var opponentName: String
    public var opponentRating: Int?
    public var clock: ChessClock?
    public var outcome: GameOutcome?
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), mode: GameMode, startFEN: String = GameState.standardFEN, uciMoves: [String] = [],
                playerColor: PieceColor = .white, opponentName: String = "", opponentRating: Int? = nil,
                clock: ChessClock? = nil, outcome: GameOutcome? = nil, createdAt: Date = .now, updatedAt: Date = .now) {
        self.id = id; self.mode = mode; self.startFEN = startFEN; self.uciMoves = uciMoves
        self.playerColor = playerColor; self.opponentName = opponentName; self.opponentRating = opponentRating
        self.clock = clock; self.outcome = outcome; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    public func state() throws -> GameState {
        var g = try GameState(fen: startFEN, uciMoves: uciMoves)
        if let o = outcome, g.outcome == nil { g.end(o) }
        return g
    }
}
