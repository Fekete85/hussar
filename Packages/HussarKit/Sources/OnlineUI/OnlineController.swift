import Foundation
import Observation
import AppKit
import CryptoKit
import UserNotifications
import ChessCore
import BoardUI
import Persistence
import Online

/// Lichess play. Fair play (GOAL §2, ADR-0005): this module cannot reach the engine, Maia or the
/// coach; an online game shows only the board, moves, clocks and the owner's own notes.
@MainActor
@Observable
public final class OnlineController {
    public enum Status: Equatable { case signedOut, signingIn, connecting, online, offline(String) }

    public private(set) var status: Status = .signedOut
    public private(set) var user: LichessUser?
    public private(set) var games: [PlayingGame] = []
    public private(set) var challenges: [(id: String, from: String, speed: String, unlimited: Bool)] = []
    public private(set) var seeking = false
    public private(set) var lastError: String?
    public private(set) var current: OnlineGameController?
    public var yourMoveCount: Int { games.filter(\.isMyTurn).count }

    /// Called with the PGN of every finished game (the app imports it for review after the game).
    public var onFinishedGame: (String, PieceColor, String) -> Void = { _, _, _ in }

    let store: GameStore?
    private let base: URL
    private let transport: LichessTransport
    private let offline: Bool
    private var client: LichessClient?
    private var eventTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var seekTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var notifiedTurns: Set<String> = []
    private var imported: Set<String> = []

    public init(store: GameStore?, arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.store = store
        offline = arguments.contains("-offline")
        if arguments.contains("-lichessStub") {
            transport = StubTransport(); base = URL(string: "https://stub.invalid")!
        } else {
            transport = URLSessionTransport(); base = URL(string: "https://lichess.org")!
        }
        let token = arguments.contains("-lichessStub") ? "stub" : TokenStore.load()
        if let token { connect(token: token) }
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resync() }
        })
    }

    // MARK: Sign-in

    /// The app icon as PNG (256 px) for the browser's "signed in" page.
    static func appIconPNG() -> Data? {
        let img = NSApp?.applicationIconImage ?? NSImage()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Opens the review of a finished game (set by the app; the analysis lives outside the online modules).
    public var onReview: ((GameRecord) -> Void)?

    /// A short message for the UI; nil for a cancelled request (e.g. the seek ends when the game starts).
    nonisolated static func describe(_ error: Error) -> String? { lichessErrorMessage(error) }

    public func signIn() {
        guard !offline else { status = .offline("offline"); return }
        status = .signingIn
        let auth = LichessAuth(base: base), transport = transport
        let ua = "Hussar/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")"
        Task {
            do {
                let token = try await auth.signIn(open: { url in DispatchQueue.main.async { NSWorkspace.shared.open(url) } },
                                                  transport: transport, userAgent: ua, iconPNG: Self.appIconPNG())
                TokenStore.save(token)
                connect(token: token)
            } catch {
                status = .signedOut; lastError = Self.describe(error)
            }
        }
    }

    public func signOut() {
        eventTask?.cancel(); pollTask?.cancel(); current?.stop(); current = nil
        let c = client
        Task { await c?.revoke() }
        TokenStore.delete()
        client = nil; user = nil; games = []; challenges = []; status = .signedOut
    }

    private func connect(token: String) {
        guard !offline else { status = .offline("offline"); return }
        status = .connecting
        let c = LichessClient(base: base, token: token, transport: transport)
        client = c
        Task {
            do {
                user = try await c.account()
                status = .online
                await refresh()
                startEvents()
                startPolling()
            } catch LichessError.http(401) {
                TokenStore.delete(); status = .signedOut
            } catch {
                status = .offline(Self.describe(error) ?? "")
            }
        }
    }

    /// After sleep/wake: refresh the list and restart the event stream.
    public func resync() {
        guard client != nil, status != .signedOut else { return }
        eventTask?.cancel()
        Task { await refresh(); startEvents() }
    }

    public func refresh() async {
        guard let c = client else { return }
        do {
            let list = try await c.playing()
            let newTurns = list.filter { $0.isMyTurn && !notifiedTurns.contains($0.id) && $0.id != current?.id }
            for g in newTurns { notify(title: L("Your move"), body: L("Your move against %@", g.opponent)) }
            notifiedTurns = Set(list.filter(\.isMyTurn).map(\.id))
            games = list.sorted { ($0.isMyTurn ? 0 : 1, $0.id) < ($1.isMyTurn ? 0 : 1, $1.id) }
            if status != .online { status = .online }
        } catch {
            if case LichessError.http = error { lastError = Self.describe(error) } else { status = .offline(Self.describe(error) ?? "") }
        }
    }

    // MARK: Event stream (one global stream, reconnect with backoff)

    private func startEvents() {
        eventTask?.cancel()
        guard let c = client else { return }
        eventTask = Task { [weak self] in
            var delay = 2.0
            while !Task.isCancelled {
                do {
                    for try await line in try await c.eventStream() {
                        delay = 2
                        guard let e = LichessParse.event(line) else { continue }
                        await self?.handle(e)
                    }
                } catch {}
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 60)
            }
        }
    }

    private func handle(_ e: LichessEvent) async {
        switch e {
        case .gameStart(let id):
            seeking = false; seekTask?.cancel()
            await refresh()
            if current == nil { open(id) }
        case .gameFinish(let id):
            await refresh()
            importFinished(id, color: current?.id == id ? current?.state?.myColor : nil)
        case .challenge(let id, let from, let speed, _, let unlimited):
            if !challenges.contains(where: { $0.id == id }) {
                challenges.append((id, from, speed, unlimited))
                notify(title: L("New challenge"), body: L("%@ challenges you", from))
            }
        case .challengeCanceled(let id), .challengeDeclined(let id):
            challenges.removeAll { $0.id == id }
        }
    }

    /// Correspondence opponents move without events: check the list every two minutes.
    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                await self?.refresh()
            }
        }
    }

    // MARK: Lobby actions

    public func seek(_ s: LichessClient.Seek) {
        guard let c = client else { return }
        seeking = true; lastError = nil
        seekTask = Task {
            do { try await c.seek(s) } catch { lastError = Self.describe(error) }
            if case .correspondence = s { seeking = false; await refresh() }
        }
    }

    public func cancelSeek() { seekTask?.cancel(); seeking = false }

    public func challenge(_ username: String, minutes: Int?, increment: Int, days: Int?) {
        guard let c = client, !username.isEmpty else { return }
        Task {
            do { _ = try await c.challenge(username, clockMinutes: minutes, increment: increment, days: days); lastError = nil }
            catch { lastError = Self.describe(error) }
        }
    }

    public func accept(_ id: String) {
        guard let c = client else { return }
        challenges.removeAll { $0.id == id }
        Task { do { try await c.accept(challenge: id) } catch { lastError = Self.describe(error) } }
    }

    public func decline(_ id: String) {
        guard let c = client else { return }
        challenges.removeAll { $0.id == id }
        Task { try? await c.decline(challenge: id) }
    }

    public func open(_ id: String) {
        guard let c = client, let me = user else { return }
        current?.stop()
        current = OnlineGameController(id: id, client: c, me: me.id, store: store) { [weak self] state in
            self?.importFinished(state.id, color: state.myColor)
            Task { await self?.refresh() }
        } moved: { [weak self] in Task { await self?.refresh() } }
    }

    public func close() { current?.stop(); current = nil }

    private func importFinished(_ id: String, color: PieceColor?) {
        guard let c = client, !imported.contains(id) else { return }
        imported.insert(id)
        let mine = color ?? games.first { $0.id == id }?.color ?? .white
        Task {
            if let pgn = try? await c.exportPGN(id) { onFinishedGame(pgn, mine, id) }
        }
    }

    // MARK: Notifications

    public static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func notify(title: String, body: String) {
        Sounds.play(.notify)
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

/// One Lichess game on screen. Deliberately offers no hints, analysis or coach (fair play).
@MainActor
@Observable
public final class OnlineGameController {
    public let id: String
    public let board = BoardModel()
    public private(set) var state: OnlineGameState?
    public private(set) var game: GameState?
    public private(set) var notes: [Note] = []
    public private(set) var error: String?
    /// After a break: show the owner's latest note (no AI in online games).
    public var showNotesReminder = false
    private let client: LichessClient
    private let me: String
    private let store: GameStore?
    private var task: Task<Void, Never>?
    private let finished: (OnlineGameState) -> Void
    private let moved: () -> Void

    init(id: String, client: LichessClient, me: String, store: GameStore?, finished: @escaping (OnlineGameState) -> Void, moved: @escaping () -> Void) {
        self.id = id; self.client = client; self.me = me; self.store = store; self.finished = finished; self.moved = moved
        board.onMoveRequest = { [weak self] f, t, p in self?.play(from: f, to: t, promotion: p) }
        notes = (try? store?.notes(gameID: noteID)) ?? []
        start()
    }

    /// Notes of a Lichess game are stored under a stable UUID derived from the game id.
    var noteID: UUID {
        let h = Array(SHA256.hash(data: Data("lichess-\(id)".utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }

    private func start() {
        task = Task { [weak self, client, id, me] in
            do {
                for try await line in try await client.gameStream(id) {
                    guard let self else { return }
                    var s = self.state
                    LichessParse.gameLine(line, into: &s, me: me)
                    if let s, s != self.state { self.update(s) }
                }
            } catch { self?.error = OnlineController.describe(error) }
        }
    }

    private func update(_ s: OnlineGameState) {
        let wasOver = state?.isOver ?? false
        let previous = game
        state = s
        guard let g = try? s.game() else { return }
        game = g
        board.orientation = s.myColor
        if let p = previous, g.moves.count == p.moves.count + 1, Array(g.uciMoves.prefix(p.moves.count)) == p.uciMoves {
            board.animateLastMove(of: g)
        } else {
            board.show(g)
        }
        board.movableSide = s.isMyTurn ? s.myColor : nil
        if s.isOver && !wasOver { finished(s) }
    }

    func play(from: Sq, to: Sq, promotion: PieceKind?) {
        guard let s = state, s.isMyTurn, var g = game, (try? g.play(from: from, to: to, promotion: promotion)) != nil, let uci = g.lastMove?.uci else {
            if let game { board.show(game) }
            return
        }
        // optimistic: show the move, send it; the stream confirms (or the board is redrawn)
        game = g; board.animateLastMove(of: g); board.movableSide = nil
        Task {
            do { try await client.move(id, uci: uci); moved() }
            catch { self.error = OnlineController.describe(error); if let s = self.state, let back = try? s.game() { self.game = back; self.board.show(back); self.board.movableSide = s.myColor } }
        }
    }

    public func resign() { Task { try? await client.resign(id) } }
    public func offerDraw() { Task { try? await client.draw(id, accept: true) } }

    public func addNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        try? store?.addNote(t, gameID: noteID)
        notes = (try? store?.notes(gameID: noteID)) ?? notes
    }

    func stop() { task?.cancel() }
}
