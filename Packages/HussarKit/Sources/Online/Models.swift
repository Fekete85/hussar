import Foundation
import ChessCore

public struct LichessUser: Sendable, Equatable, Codable { public let id: String; public let username: String }

/// One of the owner's ongoing games (`/api/account/playing`).
public struct PlayingGame: Sendable, Equatable, Identifiable {
    public let id: String
    public let opponent: String
    public let isMyTurn: Bool
    public let color: PieceColor
    public let speed: String          // rapid, classical, correspondence, …
    public let secondsLeft: Int?
    public let fen: String
}

public struct OnlineClock: Sendable, Equatable {
    public var white: Duration
    public var black: Duration
    public var increment: Duration
}

/// The state of a Board API game (`gameFull` then `gameState` lines).
public struct OnlineGameState: Sendable, Equatable {
    public var id: String
    public var white: String
    public var black: String
    public var myColor: PieceColor
    public var initialFEN: String
    public var moves: [String]          // UCI
    public var status: String           // started, mate, resign, outoftime, draw, aborted, …
    public var winner: PieceColor?
    public var clock: OnlineClock?
    public var daysPerTurn: Int?
    public var speed: String
    public var drawOffer: PieceColor?
    /// Initial clock time of a real-time game (for "New game, same time control").
    public var initialSeconds: Int? = nil

    /// The seek for a new game with the same time control, if the Board API allows seeking it
    /// (rapid/classical: estimated duration ≥ 8 minutes; correspondence: Lichess's day values).
    public var sameTimeControlSeek: LichessClient.Seek? {
        if let d = daysPerTurn { return [1, 2, 3, 5, 7, 10, 14].contains(d) ? .correspondence(days: d) : nil }
        guard let initial = initialSeconds, let c = clock else { return nil }
        let inc = Int(c.increment.components.seconds)
        guard initial + 40 * inc >= 8 * 60 else { return nil }
        return .realTime(minutes: initial / 60, increment: inc)
    }

    /// The finished game as a record (for the review after the game: never while it runs).
    public var finishedRecord: GameRecord? {
        guard isOver, status != "aborted", !moves.isEmpty else { return nil }
        let outcome: GameOutcome
        switch (status, winner) {
        case ("mate", let w?): outcome = .checkmate(winner: w)
        case ("resign", let w?): outcome = .resigned(winner: w)
        case ("outoftime", let w?), ("timeout", let w?): outcome = .timeout(winner: w)
        case ("stalemate", _): outcome = .stalemate
        case (_, let w?): outcome = .resigned(winner: w)
        default: outcome = .drawAgreed
        }
        var r = GameRecord(mode: .lichess, startFEN: initialFEN, uciMoves: moves, playerColor: myColor,
                           opponentName: myColor == .white ? black : white, outcome: outcome)
        r.id = GameRecord.lichessID(id)
        return r
    }

    public var isOver: Bool { !["created", "started"].contains(status) }
    public var sideToMove: PieceColor { moves.count % 2 == 0 ? whiteFirst : whiteFirst.opposite }
    var whiteFirst: PieceColor { initialFEN.split(separator: " ").dropFirst().first == "b" ? .black : .white }
    public var isMyTurn: Bool { !isOver && sideToMove == myColor }

    public func game() throws -> GameState { try GameState(fen: initialFEN, uciMoves: moves) }
}

/// Events of `/api/stream/event`.
public enum LichessEvent: Sendable, Equatable {
    case gameStart(id: String)
    case gameFinish(id: String)
    case challenge(id: String, from: String, speed: String, rated: Bool, unlimited: Bool)
    case challengeCanceled(id: String)
    case challengeDeclined(id: String)
}

enum JSON {
    static func object(_ line: String) -> [String: Any]? {
        guard !line.isEmpty, let d = line.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
}

public enum LichessParse {
    public static func event(_ line: String) -> LichessEvent? {
        guard let o = JSON.object(line), let type = o["type"] as? String else { return nil }
        switch type {
        case "gameStart", "gameFinish":
            guard let g = o["game"] as? [String: Any], let id = (g["gameId"] ?? g["id"]) as? String else { return nil }
            return type == "gameStart" ? .gameStart(id: id) : .gameFinish(id: id)
        case "challenge":
            guard let c = o["challenge"] as? [String: Any], let id = c["id"] as? String else { return nil }
            let from = ((c["challenger"] as? [String: Any])?["name"] as? String) ?? "?"
            let tc = c["timeControl"] as? [String: Any]
            return .challenge(id: id, from: from, speed: c["speed"] as? String ?? "", rated: c["rated"] as? Bool ?? false,
                              unlimited: (tc?["type"] as? String) == "unlimited")
        case "challengeCanceled": return ((o["challenge"] as? [String: Any])?["id"] as? String).map { .challengeCanceled(id: $0) }
        case "challengeDeclined": return ((o["challenge"] as? [String: Any])?["id"] as? String).map { .challengeDeclined(id: $0) }
        default: return nil
        }
    }

    /// Applies one game-stream line to the state (gameFull creates it).
    public static func gameLine(_ line: String, into state: inout OnlineGameState?, me: String) {
        guard let o = JSON.object(line), let type = o["type"] as? String else { return }
        switch type {
        case "gameFull":
            let white = o["white"] as? [String: Any] ?? [:], black = o["black"] as? [String: Any] ?? [:]
            let wName = white["name"] as? String ?? white["id"] as? String ?? "?"
            let bName = black["name"] as? String ?? black["id"] as? String ?? "?"
            let myColor: PieceColor = ((black["id"] as? String)?.lowercased() == me.lowercased()) ? .black : .white
            let fen = (o["initialFen"] as? String).flatMap { $0 == "startpos" ? nil : $0 } ?? GameState.standardFEN
            let clock = o["clock"] as? [String: Any]
            var s = OnlineGameState(id: o["id"] as? String ?? "", white: wName, black: bName, myColor: myColor, initialFEN: fen,
                                    moves: [], status: "started", winner: nil,
                                    clock: clock.map { _ in OnlineClock(white: .zero, black: .zero, increment: .zero) },
                                    daysPerTurn: o["daysPerTurn"] as? Int, speed: o["speed"] as? String ?? "", drawOffer: nil)
            if let st = o["state"] as? [String: Any] { apply(st, to: &s) }
            if let c = clock, let inc = c["increment"] as? Int, s.clock != nil { s.clock?.increment = .milliseconds(inc) }
            if let c = clock, let initial = c["initial"] as? Int { s.initialSeconds = initial / 1000 }
            state = s
        case "gameState":
            if var s = state { apply(o, to: &s); state = s }
        default: break
        }
    }

    static func apply(_ st: [String: Any], to s: inout OnlineGameState) {
        s.moves = (st["moves"] as? String ?? "").split(separator: " ").map(String.init)
        s.status = st["status"] as? String ?? s.status
        s.winner = (st["winner"] as? String).map { $0 == "white" ? .white : .black }
        if let w = st["wtime"] as? Int, let b = st["btime"] as? Int {
            s.clock = OnlineClock(white: .milliseconds(w), black: .milliseconds(b),
                                  increment: .milliseconds(st["winc"] as? Int ?? 0))
        }
        if st["wdraw"] as? Bool == true { s.drawOffer = .white } else if st["bdraw"] as? Bool == true { s.drawOffer = .black } else { s.drawOffer = nil }
    }

    public static func playing(_ data: Data) -> [PlayingGame] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = o["nowPlaying"] as? [[String: Any]] else { return [] }
        return list.compactMap { g in
            guard let id = g["gameId"] as? String else { return nil }
            return PlayingGame(id: id, opponent: (g["opponent"] as? [String: Any])?["username"] as? String ?? "?",
                               isMyTurn: g["isMyTurn"] as? Bool ?? false, color: g["color"] as? String == "black" ? .black : .white,
                               speed: g["speed"] as? String ?? "", secondsLeft: g["secondsLeft"] as? Int, fen: g["fen"] as? String ?? "")
        }
    }
}
