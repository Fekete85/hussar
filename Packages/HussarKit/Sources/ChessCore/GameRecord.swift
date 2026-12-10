import Foundation
import CryptoKit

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
    /// Maia's rating follows the owner's (adaptive); nil in records before 1.1.
    public var adaptiveOpponent: Bool?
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

    /// "New game" / "Swap colours" on the end card: the same settings, a fresh game.
    public func rematch(swapColours: Bool, adaptiveRating: Int) -> GameRecord {
        var r = GameRecord(mode: mode, startFEN: GameState.standardFEN, playerColor: swapColours ? playerColor.opposite : playerColor,
                           opponentName: opponentName, opponentRating: adaptiveOpponent == true ? adaptiveRating : opponentRating,
                           clock: clock.map { ChessClock(initial: $0.initial, increment: $0.increment) })
        r.adaptiveOpponent = adaptiveOpponent
        return r
    }

    /// A stable record id per Lichess game, so a re-import (or an early review) updates the same game.
    public static func lichessID(_ gameID: String) -> UUID {
        let h = Array(SHA256.hash(data: Data("lichess-game-\(gameID)".utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }

    public func state() throws -> GameState {
        var g = try GameState(fen: startFEN, uciMoves: uciMoves)
        if let o = outcome, g.outcome == nil { g.end(o) }
        return g
    }
}
