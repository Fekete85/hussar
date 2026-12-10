import Foundation

/// Lichess API client for the Board API (ADR-0005: imports only ChessCore – no engine, Maia or coach).
/// Rules: one request at a time; after HTTP 429 wait a minute; User-Agent "Hussar/<version>" only.
public actor LichessClient {
    public let base: URL
    public let userAgent: String
    private let transport: LichessTransport
    private var token: String?
    /// Waits instead of real sleeping in tests.
    private let sleep: @Sendable (Duration) async throws -> Void
    private var tail: Task<Void, Never>?
    public private(set) var rateLimitedUntil: Date?

    public init(base: URL = URL(string: "https://lichess.org")!, token: String?, transport: LichessTransport = URLSessionTransport(),
                version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.base = base; self.token = token; self.transport = transport; self.sleep = sleep
        userAgent = "Hussar/\(version)"
    }

    public func setToken(_ t: String?) { token = t }
    public var isSignedIn: Bool { token != nil }

    // MARK: Requests (serial)

    func request(_ path: String, method: String = "GET", form: [String: String]? = nil, accept: String = "application/json") throws -> URLRequest {
        var r = URLRequest(url: base.appending(path: path))
        r.httpMethod = method
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let form {
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var c = URLComponents(); c.queryItems = form.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            r.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        }
        return r
    }

    /// Runs requests strictly one after another; a 429 pauses the queue for 60 s and retries once.
    func send(_ r: URLRequest) async throws -> Data {
        let previous = tail
        let work = Task { () -> Result<Data, Error> in
            await previous?.value
            do {
                var (data, status) = try await transport.data(for: r)
                if status == 429 {
                    rateLimitedUntil = Date().addingTimeInterval(60)
                    try await sleep(.seconds(60))
                    rateLimitedUntil = nil
                    (data, status) = try await transport.data(for: r)
                    if status == 429 { throw LichessError.rateLimited }
                }
                guard (200..<300).contains(status) else { throw LichessError.http(status) }
                return .success(data)
            } catch { return .failure(error) }
        }
        tail = Task { _ = await work.value }
        return try await work.value.get()
    }

    // MARK: API

    public func account() async throws -> LichessUser {
        let d = try await send(request("api/account"))
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let id = o["id"] as? String,
              let name = o["username"] as? String else { throw LichessError.badResponse }
        return LichessUser(id: id, username: name)
    }

    public func playing() async throws -> [PlayingGame] {
        LichessParse.playing(try await send(request("api/account/playing", form: nil)))
    }

    public func move(_ gameID: String, uci: String, offeringDraw: Bool = false) async throws {
        var path = "api/board/game/\(gameID)/move/\(uci)"
        if offeringDraw { path += "?offeringDraw=true" }
        _ = try await send(request(path, method: "POST"))
    }

    public func resign(_ gameID: String) async throws { _ = try await send(request("api/board/game/\(gameID)/resign", method: "POST")) }
    public func abort(_ gameID: String) async throws { _ = try await send(request("api/board/game/\(gameID)/abort", method: "POST")) }
    public func draw(_ gameID: String, accept: Bool) async throws {
        _ = try await send(request("api/board/game/\(gameID)/draw/\(accept ? "yes" : "no")", method: "POST"))
    }

    /// Seek parameters (Board API: rapid, classical, correspondence).
    public enum Seek: Sendable, Equatable {
        case realTime(minutes: Int, increment: Int)
        case correspondence(days: Int)
        var form: [String: String] {
            switch self {
            case .realTime(let m, let i): ["time": "\(m)", "increment": "\(i)", "rated": "true", "variant": "standard"]
            case .correspondence(let d): ["days": "\(d)", "rated": "true", "variant": "standard"]
            }
        }
        /// Board API real-time seeks must be rapid or slower: estimated time ≥ 8 minutes.
        public var isAllowed: Bool {
            switch self {
            case .realTime(let m, let i): Double(m) * 60 + Double(i) * 40 >= 480
            case .correspondence(let d): [1, 2, 3, 5, 7, 10, 14].contains(d)
            }
        }
    }

    /// Creates a seek. A real-time seek stays open until a game starts (cancel the task to stop it).
    public func seek(_ s: Seek) async throws {
        guard s.isAllowed else { throw LichessError.http(400) }
        let r = try request("api/board/seek", method: "POST", form: s.form)
        if case .correspondence = s { _ = try await send(r); return }
        for try await _ in try await transport.lines(for: r) {}
    }

    /// Challenges a friend. `days == nil && clock == nil` → unlimited (if Lichess accepts it).
    public func challenge(_ username: String, clockMinutes: Int? = nil, increment: Int = 0, days: Int? = nil, rated: Bool = false) async throws -> String {
        var form = ["rated": rated ? "true" : "false", "variant": "standard"]
        if let m = clockMinutes { form["clock.limit"] = "\(m * 60)"; form["clock.increment"] = "\(increment)" }
        if let d = days { form["days"] = "\(d)" }
        let d = try await send(request("api/challenge/\(username)", method: "POST", form: form))
        let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        return ((o?["challenge"] as? [String: Any])?["id"] ?? o?["id"]) as? String ?? ""
    }

    public func accept(challenge id: String) async throws { _ = try await send(request("api/challenge/\(id)/accept", method: "POST")) }
    public func decline(challenge id: String) async throws { _ = try await send(request("api/challenge/\(id)/decline", method: "POST")) }

    /// The PGN of a finished game (for review after the game).
    public func exportPGN(_ gameID: String) async throws -> String {
        let d = try await send(request("game/export/\(gameID)", accept: "application/x-chess-pgn"))
        return String(decoding: d, as: UTF8.self)
    }

    /// `/api/stream/event` – one global stream.
    public func eventStream() async throws -> AsyncThrowingStream<String, Error> {
        try await transport.lines(for: request("api/stream/event", accept: "application/x-ndjson"))
    }

    public func gameStream(_ id: String) async throws -> AsyncThrowingStream<String, Error> {
        try await transport.lines(for: request("api/board/game/stream/\(id)", accept: "application/x-ndjson"))
    }

    /// Revokes the token (sign-out).
    public func revoke() async {
        if token != nil, let r = try? request("api/token", method: "DELETE") { _ = try? await send(r) }
        token = nil
    }
}
