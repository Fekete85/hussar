import Foundation
import CryptoKit
import Observation
import AppKit
import ChessCore
import Persistence
import LocalUI
import OnlineUI

/// App-wide state: the store, the open local game and the sidebar selection.
@MainActor
@Observable
public final class AppModel {
    public enum Section: String, Hashable, CaseIterable { case play, puzzles, endgames, lichess, history }

    public var section: Section? = .play
    public private(set) var game: LocalGameController?
    /// The post-game review being shown (replaces the game screen while open).
    public private(set) var review: ReviewController?
    /// Idle time after which coming back shows "Where was I?".
    public static let recapAfter: TimeInterval = 30 * 60
    private let recapNow: Bool
    private var lastActive = Date()
    public private(set) var startupError: String?
    public var showNewGame = false
    public var showOnboarding = false
    @ObservationIgnored public private(set) lazy var puzzles = PuzzleController(store: store, engines: engines, testHooks: testHooks,
                                                                                allDue: ProcessInfo.processInfo.arguments.contains("-cardsDueNow"))
    @ObservationIgnored public private(set) lazy var endgames = EndgameController(engines: engines, testHooks: testHooks)
    private let testHooks: Bool
    @ObservationIgnored public private(set) lazy var onboarding = OnboardingModel(engines: engines)
    public let store: GameStore?
    public let engines: Engines
    public let online: OnlineController
    private var observers: [NSObjectProtocol] = []

    /// `HUSSAR_UITEST=1` (or launch argument `-uitest`) uses an in-memory store unless
    /// `-uitestStore <dir>` names a folder (the resume UI test relaunches on the same folder).
    public init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        var store: GameStore?
        if arguments.contains("-uitest") || arguments.contains("-uitestStore") { PlayerRating.useTestStorage() }
        do {
            if let i = arguments.firstIndex(of: "-uitestStore"), i + 1 < arguments.count {
                store = try GameStore(url: URL(fileURLWithPath: arguments[i + 1]))
            } else if arguments.contains("-uitest") {
                store = try GameStore(inMemory: true)
            } else {
                store = try GameStore()
            }
        } catch {
            startupError = error.localizedDescription
        }
        self.store = store
        if arguments.contains("-offline") { NetworkGuard.install() }
        engines = Engines.bundled(arguments: arguments)
        online = OnlineController(store: store, arguments: arguments)
        recapNow = arguments.contains("-recapNow")
        testHooks = arguments.contains("-uitestHooks")
        // first launch: onboarding (UI tests skip it unless they ask for it)
        let testing = arguments.contains("-uitest") || arguments.contains("-uitestStore")
        showOnboarding = arguments.contains("-showOnboarding") || (!testing && !UserDefaults.standard.bool(forKey: "onboarded"))
        if let d = UserDefaults.standard.object(forKey: "lastActive") as? Date { lastActive = d }
        if let i = arguments.firstIndex(of: "-demoPGN"), i + 1 < arguments.count,
           let text = try? String(contentsOfFile: arguments[i + 1], encoding: .utf8),
           let doc = try? PGN.parse(text) {
            // screenshots and UI tests: start from a known game
            let rec = GameRecord(mode: .analysis, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves)
            game = try? LocalGameController(record: rec, store: store, engines: engines)
        } else if let rec = try? store?.openGame() {
            game = try? LocalGameController(record: rec, store: store, engines: engines)
        }
        // UI tests / screenshots: open the review of a known game
        if let i = arguments.firstIndex(of: "-reviewPGN"), i + 1 < arguments.count,
           let text = try? String(contentsOfFile: arguments[i + 1], encoding: .utf8), let doc = try? PGN.parse(text) {
            review = try? ReviewController(record: GameRecord(mode: .practice, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves,
                                                               playerColor: .white, opponentName: "Maia", outcome: doc.game.outcome),
                                           store: store, engines: engines)
        }
        online.onFinishedGame = { [weak self] pgn, color, id in self?.importLichess(pgn: pgn, color: color, id: id) }
        let center = NotificationCenter.default
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // inactive: clock paused, Stockfish stopped, nothing thinks in the background
                    self?.game?.appDidDeactivate()
                    self?.engines.pause()
                    self?.lastActive = .now
                    UserDefaults.standard.set(Date.now, forKey: "lastActive")
                }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameBack() }
        })
    }

    /// The UI language for coach texts (set by the root view from its locale).
    public var coachLanguage: NotationLanguage = .english

    /// "Where was I?" for a local game after a long break (no AI for Lichess games, M5).
    func cameBack() {
        defer { lastActive = .now }
        guard recapNow || Date.now.timeIntervalSince(lastActive) >= Self.recapAfter else { return }
        online.resync()
        if section == .lichess, let og = online.current {
            og.showNotesReminder = true          // online: the owner's notes only, no AI
        } else if let g = game, !g.isOver {
            g.makeRecap(language: coachLanguage)
        }
    }

    /// A finished Lichess game goes into the history; its review is available from there.
    func importLichess(pgn: String, color: PieceColor, id: String) {
        guard let doc = try? PGN.parse(pgn) else { return }
        let opponent = doc.tags.first { $0.0 == (color == .white ? "Black" : "White") }?.1 ?? "Lichess"
        var rec = GameRecord(mode: .lichess, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves, playerColor: color,
                             opponentName: opponent, outcome: doc.game.outcome)
        // a stable id per Lichess game, so a re-import updates instead of duplicating
        let h = Array(SHA256.hash(data: Data("lichess-game-\(id)".utf8)))
        rec.id = UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
        try? store?.save(rec, isOpen: false)
    }

    public func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "onboarded")
        showOnboarding = false
    }

    public func showReview(_ record: GameRecord) {
        game?.save()
        review = try? ReviewController(record: record, store: store, engines: engines)
        section = .play
    }

    public func closeReview() { review = nil }

    public func newGame(_ choice: NewGameChoice) {
        open(choice.record())

        showNewGame = false
    }

    public func open(_ record: GameRecord) {
        review = nil
        game?.save()
        game?.stop()
        game = try? LocalGameController(record: record, store: store, engines: engines)
        game?.save()
        section = .play
    }

    public func recentGames() -> [GameRecord] { (try? store?.recentGames()) ?? [] }
}
