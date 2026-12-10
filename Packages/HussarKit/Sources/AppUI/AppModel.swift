import Foundation
import Observation
import AppKit
import ChessCore
import Persistence
import LocalUI

/// App-wide state: the store, the open local game and the sidebar selection.
@MainActor
@Observable
public final class AppModel {
    public enum Section: String, Hashable, CaseIterable { case play, history }

    public var section: Section? = .play
    public private(set) var game: LocalGameController?
    public private(set) var startupError: String?
    public var showNewGame = false
    public let store: GameStore?
    public let engines: Engines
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
        engines = Engines.bundled(arguments: arguments)
        if let i = arguments.firstIndex(of: "-demoPGN"), i + 1 < arguments.count,
           let text = try? String(contentsOfFile: arguments[i + 1], encoding: .utf8),
           let doc = try? PGN.parse(text) {
            // screenshots and UI tests: start from a known game
            let rec = GameRecord(mode: .analysis, startFEN: doc.game.startFEN, uciMoves: doc.game.uciMoves)
            game = try? LocalGameController(record: rec, store: store, engines: engines)
        } else if let rec = try? store?.openGame() {
            game = try? LocalGameController(record: rec, store: store, engines: engines)
        }
        let center = NotificationCenter.default
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    // inactive: clock paused, Stockfish stopped, nothing thinks in the background
                    self?.game?.appDidDeactivate()
                    self?.engines.pause()
                }
            })
        }
    }

    public func newGame(_ choice: NewGameChoice) {
        open(choice.record())

        showNewGame = false
    }

    public func open(_ record: GameRecord) {
        game?.save()
        game?.stop()
        game = try? LocalGameController(record: record, store: store, engines: engines)
        game?.save()
        section = .play
    }

    public func recentGames() -> [GameRecord] { (try? store?.recentGames()) ?? [] }
}
