import Foundation
import SQLite3
import ChessCore

/// A Lichess puzzle (CC0). The stored FEN is before the opponent's move; `moves[0]` is that move,
/// then the solver's moves alternate with the replies.
public struct Puzzle: Sendable, Equatable, Identifiable {
    public let id: String
    public let fen: String
    public let moves: [String]
    public let rating: Int
    public let themes: [String]
    public init(id: String, fen: String, moves: [String], rating: Int, themes: [String]) {
        self.id = id; self.fen = fen; self.moves = moves; self.rating = rating; self.themes = themes
    }
}

/// Read-only access to the bundled puzzle and opening database.
public final class PuzzleStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()

    public init(url: URL) throws {
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            throw TrainingError.database(url.path)
        }
    }
    deinit { sqlite3_close(db) }

    /// The bundled database (Contents/Resources/puzzles.sqlite).
    public static func bundled() -> PuzzleStore? {
        Bundle.main.url(forResource: "puzzles", withExtension: "sqlite").flatMap { try? PuzzleStore(url: $0) }
    }

    /// Puzzles around a rating, optionally with a theme, not in `exclude`, in random order.
    public func puzzles(theme: String? = nil, rating: ClosedRange<Int>, exclude: Set<String> = [], limit: Int = 20) -> [Puzzle] {
        var sql = "SELECT id, fen, moves, rating, themes FROM puzzle WHERE rating BETWEEN ? AND ?"
        if theme != nil { sql += " AND themes LIKE ?" }
        sql += " ORDER BY random() LIMIT ?"
        return query(sql, bind: { s in
            sqlite3_bind_int(s, 1, Int32(rating.lowerBound)); sqlite3_bind_int(s, 2, Int32(rating.upperBound))
            var i: Int32 = 3
            if let theme { sqlite3_bind_text(s, i, "% \(theme) %", -1, SQLITE_TRANSIENT); i += 1 }
            sqlite3_bind_int(s, i, Int32(limit + exclude.count))
        }).filter { !exclude.contains($0.id) }.prefix(limit).map { $0 }
    }

    public func puzzle(id: String) -> Puzzle? {
        query("SELECT id, fen, moves, rating, themes FROM puzzle WHERE id = ?", bind: { sqlite3_bind_text($0, 1, id, -1, SQLITE_TRANSIENT) }).first
    }

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db, "SELECT count(*) FROM puzzle", -1, &s, nil) == SQLITE_OK, sqlite3_step(s) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(s, 0))
    }

    /// Opening names with their main line (SAN tokens).
    public func openings() -> [(eco: String, name: String, san: [String])] {
        lock.lock(); defer { lock.unlock() }
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db, "SELECT eco, name, pgn FROM opening", -1, &s, nil) == SQLITE_OK else { return [] }
        var out: [(String, String, [String])] = []
        while sqlite3_step(s) == SQLITE_ROW {
            let pgn = String(cString: sqlite3_column_text(s, 2))
            let san = pgn.split(separator: " ").map(String.init).filter { !$0.hasSuffix(".") }
            out.append((String(cString: sqlite3_column_text(s, 0)), String(cString: sqlite3_column_text(s, 1)), san))
        }
        return out
    }

    private func query(_ sql: String, bind: (OpaquePointer?) -> Void) -> [Puzzle] {
        lock.lock(); defer { lock.unlock() }
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return [] }
        bind(s)
        var out: [Puzzle] = []
        while sqlite3_step(s) == SQLITE_ROW {
            out.append(Puzzle(id: String(cString: sqlite3_column_text(s, 0)), fen: String(cString: sqlite3_column_text(s, 1)),
                              moves: String(cString: sqlite3_column_text(s, 2)).split(separator: " ").map(String.init),
                              rating: Int(sqlite3_column_int(s, 3)),
                              themes: String(cString: sqlite3_column_text(s, 4)).split(separator: " ").map(String.init)))
        }
        return out
    }
}

let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum TrainingError: Error { case database(String), badPuzzle }

/// Opening names from the Lichess chess-openings dataset: the longest matching main line.
public struct OpeningBook: Sendable {
    let lines: [(eco: String, name: String, san: [String])]
    public init(store: PuzzleStore) { lines = store.openings().sorted { $0.san.count > $1.san.count } }
    init(lines: [(String, String, [String])]) { self.lines = lines.sorted { $0.2.count > $1.2.count } }

    public func name(for sanMoves: [String]) -> (eco: String, name: String)? {
        let played = sanMoves.map { $0.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "#", with: "") }
        for l in lines where l.san.count <= played.count {
            if Array(played.prefix(l.san.count)) == l.san.map({ $0.replacingOccurrences(of: "+", with: "") }) { return (l.eco, l.name) }
        }
        return nil
    }
}
