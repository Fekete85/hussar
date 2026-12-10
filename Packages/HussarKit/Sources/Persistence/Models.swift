import Foundation
import SwiftData
import ChessCore

/// A game; the chess content is the Codable `GameRecord` (JSON), so the schema stays small.
@Model
public final class StoredGame {
    @Attribute(.unique) public var id: UUID
    public var mode: String
    public var isOpen: Bool
    public var updatedAt: Date
    public var recordData: Data

    init(record: GameRecord, isOpen: Bool) throws {
        id = record.id; mode = record.mode.rawValue; self.isOpen = isOpen; updatedAt = record.updatedAt
        recordData = try JSONEncoder().encode(record)
    }

    public func record() throws -> GameRecord { try JSONDecoder().decode(GameRecord.self, from: recordData) }
}

/// A note the owner writes ("my plan: …"), per game or general (gameID nil).
@Model
public final class StoredNote {
    @Attribute(.unique) public var id: UUID
    public var gameID: UUID?
    public var text: String
    public var date: Date
    init(gameID: UUID?, text: String, date: Date) { id = UUID(); self.gameID = gameID; self.text = text; self.date = date }
}

/// One message of the coach conversation of a local game.
@Model
public final class StoredCoachMessage {
    @Attribute(.unique) public var id: UUID
    public var gameID: UUID
    public var role: String      // "owner" | "coach"
    public var text: String
    public var language: String  // "en" | "hu"
    public var source: String    // "llm" | "template" | "owner"
    public var date: Date
    init(gameID: UUID, role: String, text: String, language: String, source: String, date: Date) {
        id = UUID(); self.gameID = gameID; self.role = role; self.text = text
        self.language = language; self.source = source; self.date = date
    }
}

/// A training card: a missed puzzle or one of the owner's own mistakes, scheduled by spaced repetition.
@Model
public final class StoredCard {
    @Attribute(.unique) public var id: String     // "mistake-<game>-<ply>" or "puzzle-<lichess id>"
    public var kind: String                         // "mistake" | "puzzle"
    public var fen: String
    public var solution: [String]                   // UCI, the owner's moves and the replies
    public var themes: [String]
    public var rating: Int
    public var due: Date
    public var intervalDays: Double
    public var ease: Double
    public var reps: Int
    public var lapses: Int
    public var createdAt: Date
    init(id: String, kind: String, fen: String, solution: [String], themes: [String], rating: Int, due: Date) {
        self.id = id; self.kind = kind; self.fen = fen; self.solution = solution; self.themes = themes; self.rating = rating
        self.due = due; intervalDays = 0; ease = 2.5; reps = 0; lapses = 0; createdAt = .now
    }
}

public enum HussarSchema {
    public static let models: [any PersistentModel.Type] = [StoredGame.self, StoredNote.self, StoredCoachMessage.self, StoredCard.self]
}
