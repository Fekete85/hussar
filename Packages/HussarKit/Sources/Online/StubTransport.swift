import Foundation

/// An in-process fake Lichess for UI tests (`-lichessStub`): one signed-in user, one game where it is
/// the owner's move, and an opponent who answers every move with a fixed reply. No network.
public final class StubTransport: LichessTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var moves = ["e2e4", "e7e5"]
    /// "started", or "resign" after the owner resigned (the review after the game is tested with it).
    private var status = "started"
    private var continuations: [AsyncThrowingStream<String, Error>.Continuation] = []
    private let replies = ["b8c6", "g8f6", "f8c5", "d7d6", "c8g4", "a7a6", "h7h6", "b7b5"]

    public init() {}

    public func data(for request: URLRequest) async throws -> (Data, Int) {
        let path = request.url!.path
        if path == "/api/account" { return (Data(#"{"id":"owner","username":"Owner"}"#.utf8), 200) }
        if path == "/api/account/playing" {
            let mine = lock.withLock { moves.count % 2 == 0 }
            return (Data(#"{"nowPlaying":[{"gameId":"stub1","isMyTurn":\#(mine),"color":"white","speed":"correspondence","opponent":{"username":"Friend"},"fen":""}]}"#.utf8), 200)
        }
        if path.hasPrefix("/api/board/game/stub1/move/") {
            let uci = request.url!.lastPathComponent
            let line: String = lock.withLock {
                moves.append(uci)
                moves.append(replies[min(max(0, (moves.count - 3) / 2), replies.count - 1)])
                return state()
            }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.lock.withLock { self?.continuations.forEach { $0.yield(line) } }
            }
            return (Data(#"{"ok":true}"#.utf8), 200)
        }
        if path.hasSuffix("/resign") {
            let line: String = lock.withLock { status = "resign"; return state() }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                self?.lock.withLock { self?.continuations.forEach { $0.yield(line) } }
            }
            return (Data("{}".utf8), 200)
        }
        if path.hasSuffix("/abort") || path.contains("/draw/") { return (Data("{}".utf8), 200) }
        if path.hasPrefix("/api/challenge/") { return (Data(#"{"challenge":{"id":"c1"}}"#.utf8), 200) }
        if path == "/api/board/seek" { return (Data("{}".utf8), 200) }
        if path.hasPrefix("/game/export/") { return (Data("[Event \"Stub\"]\n\n1. e4 e5 *\n".utf8), 200) }
        if path == "/api/token" { return (Data("{}".utf8), 204) }
        return (Data(), 404)
    }

    private func state() -> String {
        #"{"type":"gameState","moves":"\#(moves.joined(separator: " "))","status":"\#(status)"\#(status == "resign" ? #","winner":"black""# : "")}"#
    }

    public func lines(for request: URLRequest) async throws -> AsyncThrowingStream<String, Error> {
        let path = request.url!.path
        if path == "/api/board/game/stream/stub1" {
            let full: String = lock.withLock {
                #"{"type":"gameFull","id":"stub1","white":{"id":"owner","name":"Owner"},"black":{"id":"friend","name":"Friend"},"initialFen":"startpos","speed":"correspondence","daysPerTurn":3,"state":\#(state())}"#
            }
            return AsyncThrowingStream { c in
                c.yield(full)
                lock.withLock { continuations.append(c) }
            }
        }
        // event stream: stays open, quiet
        return AsyncThrowingStream { _ in }
    }
}
