import Foundation
import SwiftData
import ChessCore

public struct CoachMessage: Equatable, Sendable, Identifiable {
    public enum Role: String, Sendable { case owner, coach }
    public let id: UUID
    public let role: Role
    public let text: String
    public let language: String
    public let source: String
    public let date: Date
    public init(id: UUID, role: Role, text: String, language: String, source: String, date: Date) {
        self.id = id; self.role = role; self.text = text; self.language = language; self.source = source; self.date = date
    }
}

public struct Note: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let text: String
    public let date: Date
}

/// The app's single entry point to stored state. Main-actor bound (SwiftData context).
@MainActor
public final class GameStore {
    public let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    /// `inMemory` for tests and UI tests; otherwise Application Support/Hussar/Hussar.store.
    public init(inMemory: Bool = false, url: URL? = nil) throws {
        let schema = Schema(HussarSchema.models)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let dir = url ?? Self.defaultDirectory()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            config = ModelConfiguration(schema: schema, url: dir.appending(path: "Hussar.store"))
        }
        container = try ModelContainer(for: schema, configurations: [config])
        context.autosaveEnabled = false
    }

    public static func defaultDirectory() -> URL {
        URL.applicationSupportDirectory.appending(path: "Hussar", directoryHint: .isDirectory)
    }

    // MARK: Games

    /// Inserts or updates a game. `isOpen` marks the game restored on launch (at most one).
    public func save(_ record: GameRecord, isOpen: Bool) throws {
        if isOpen { try closeAll(except: record.id) }
        let id = record.id
        if let existing = try context.fetch(FetchDescriptor<StoredGame>(predicate: #Predicate { $0.id == id })).first {
            existing.recordData = try JSONEncoder().encode(record)
            existing.updatedAt = record.updatedAt
            existing.isOpen = isOpen
            existing.mode = record.mode.rawValue
        } else {
            context.insert(try StoredGame(record: record, isOpen: isOpen))
        }
        try context.save()
    }

    public func openGame() throws -> GameRecord? {
        try context.fetch(FetchDescriptor<StoredGame>(predicate: #Predicate { $0.isOpen })).first?.record()
    }

    public func game(_ id: UUID) throws -> GameRecord? {
        try context.fetch(FetchDescriptor<StoredGame>(predicate: #Predicate { $0.id == id })).first?.record()
    }

    public func recentGames(limit: Int = 50) throws -> [GameRecord] {
        var d = FetchDescriptor<StoredGame>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        d.fetchLimit = limit
        return try context.fetch(d).compactMap { try? $0.record() }
    }

    public func closeAll(except keep: UUID? = nil) throws {
        for g in try context.fetch(FetchDescriptor<StoredGame>(predicate: #Predicate { $0.isOpen })) where g.id != keep {
            g.isOpen = false
        }
        try context.save()
    }

    // MARK: Notes

    public func addNote(_ text: String, gameID: UUID?, date: Date = .now) throws {
        context.insert(StoredNote(gameID: gameID, text: text, date: date))
        try context.save()
    }

    public func notes(gameID: UUID?) throws -> [Note] {
        let d = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.gameID == gameID }, sortBy: [SortDescriptor(\.date)])
        return try context.fetch(d).map { Note(id: $0.id, text: $0.text, date: $0.date) }
    }

    // MARK: Coach history

    public func appendCoach(_ role: CoachMessage.Role, text: String, gameID: UUID, language: String, source: String, date: Date = .now) throws {
        context.insert(StoredCoachMessage(gameID: gameID, role: role.rawValue, text: text, language: language, source: source, date: date))
        try context.save()
    }

    public func coachMessages(gameID: UUID) throws -> [CoachMessage] {
        let d = FetchDescriptor<StoredCoachMessage>(predicate: #Predicate { $0.gameID == gameID }, sortBy: [SortDescriptor(\.date)])
        return try context.fetch(d).map {
            CoachMessage(id: $0.id, role: CoachMessage.Role(rawValue: $0.role) ?? .coach, text: $0.text,
                         language: $0.language, source: $0.source, date: $0.date)
        }
    }

    // MARK: Training cards

    /// Adds a card unless one with the same id exists. Returns whether it was added.
    @discardableResult
    public func addCard(id: String, kind: String, fen: String, solution: [String], themes: [String] = [], rating: Int = 0, due: Date = .now) throws -> Bool {
        if try context.fetch(FetchDescriptor<StoredCard>(predicate: #Predicate { $0.id == id })).first != nil { return false }
        context.insert(StoredCard(id: id, kind: kind, fen: fen, solution: solution, themes: themes, rating: rating, due: due))
        try context.save()
        return true
    }

    public func hasCard(id: String) -> Bool {
        ((try? context.fetchCount(FetchDescriptor<StoredCard>(predicate: #Predicate { $0.id == id }))) ?? 0) > 0
    }

    public func cards(dueBy date: Date = .now) throws -> [StoredCard] {
        try context.fetch(FetchDescriptor<StoredCard>(predicate: #Predicate { $0.due <= date }, sortBy: [SortDescriptor(\.due)]))
    }

    public func allCards() throws -> [StoredCard] { try context.fetch(FetchDescriptor<StoredCard>(sortBy: [SortDescriptor(\.due)])) }

    public func saveCards() throws { try context.save() }
}
