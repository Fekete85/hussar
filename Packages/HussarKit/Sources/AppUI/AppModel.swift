import Foundation
import CryptoKit
import Observation
import AppKit
import ChessCore
import Persistence
import LocalUI
import OnlineUI
import BoardUI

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
            // `-demoLearn`: a Learn game vs Maia 600, the owner playing the side to move
            let learn = arguments.contains("-demoLearn")
            let rec = GameRecord(mode: learn ? .learn : .analysis, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves,
                                 playerColor: learn ? doc.game.sideToMove : .white, opponentRating: learn ? 600 : nil)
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
        Sounds.preload()
        if arguments.contains("-perfDemo") { runPerfDemo() }
        online.onFinishedGame = { [weak self] pgn, color, id in self?.importLichess(pgn: pgn, color: color, id: id) }
        // review a finished Lichess game straight from its end card (analysis only after the game)
        online.onReview = { [weak self] rec in
            guard let self, rec.mode == .lichess, rec.outcome != nil else { return }
            if (try? self.store?.game(rec.id)) == nil { try? self.store?.save(rec, isOpen: false) }
            self.showReview(rec)
        }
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

    /// Performance check (D11): the app plays an animated line by itself, without UI automation
    /// in the loop, while the frame probe records; the summary is then in the `hook-frames` element.
    private func runPerfDemo() {
        let line = ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1", "f8c5", "d2d4", "e5d4", "f3d4", "c6d4", "d1d4", "e8g8", "d4c5", "d7d6"]
        guard let g = try? LocalGameController(record: GameRecord(mode: .analysis), store: store, engines: engines) else { return }
        game = g
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            FrameStats.shared.reset()
            for (i, u) in line.enumerated() {
                let from = Sq(String(u.prefix(2)))!, to = Sq(String(u.suffix(2)))!
                g.board.onMoveRequest(from, to, nil)
                if i % 5 == 4 { g.flipBoard() }
                try? await Task.sleep(for: .milliseconds(450))
            }
            try? await Task.sleep(for: .milliseconds(500))
            FrameStats.shared.freeze()
        }
    }

    /// A finished Lichess game goes into the history; its review is available from there.
    func importLichess(pgn: String, color: PieceColor, id: String) {
        guard let doc = try? PGN.parse(pgn) else { return }
        let opponent = doc.tags.first { $0.0 == (color == .white ? "Black" : "White") }?.1 ?? "Lichess"
        var rec = GameRecord(mode: .lichess, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves, playerColor: color,
                             opponentName: opponent, outcome: doc.game.outcome)
        // a stable id per Lichess game, so a re-import updates instead of duplicating
        rec.id = GameRecord.lichessID(id)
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

    /// The end card's "New game" (same settings) and "Swap colours".
    public func rematch(_ record: GameRecord, swapColours: Bool) {
        open(record.rematch(swapColours: swapColours, adaptiveRating: PlayerRating.adaptiveOpponent))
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
