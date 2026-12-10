import Foundation
import Observation
import ChessCore
import BoardUI
import Persistence

/// Owns one local game: rules state, board view state, autosave, notes.
/// M1: free play (both sides by the owner). M2 adds the Maia opponent, Learn and Practice.
@MainActor
@Observable
public final class LocalGameController {
    public private(set) var record: GameRecord
    public private(set) var game: GameState
    public let board = BoardModel()
    public private(set) var notes: [Note] = []
    public private(set) var saveError: String?
    private let store: GameStore?

    public init(record: GameRecord, store: GameStore?) throws {
        self.record = record
        self.store = store
        game = try record.state()
        board.orientation = record.playerColor
        board.onMoveRequest = { [weak self] from, to, promo in self?.userMoved(from: from, to: to, promotion: promo) }
        board.show(game)
        updateMovable()
        notes = (try? store?.notes(gameID: record.id)) ?? []
    }

    public static func newFreeGame(store: GameStore?) throws -> LocalGameController {
        try LocalGameController(record: GameRecord(mode: .analysis, opponentName: ""), store: store)
    }

    public var isOver: Bool { game.isOver }
    public var outcome: GameOutcome? { game.outcome }

    // MARK: Moves

    func userMoved(from: Sq, to: Sq, promotion: PieceKind?) {
        do {
            try game.play(from: from, to: to, promotion: promotion)
            board.animateLastMove(of: game)
            recordChanged()
        } catch {
            board.show(game) // illegal or stale request: just redraw the truth
        }
    }

    /// Plays a move typed or given in standard SAN (keyboard entry, tests).
    @discardableResult
    public func play(san: String) -> Bool {
        guard (try? game.play(san: san)) != nil else { return false }
        board.animateLastMove(of: game)
        recordChanged()
        return true
    }

    public func takeBack() {
        guard !game.moves.isEmpty else { return }
        let plies = record.mode == .analysis ? 1 : (game.sideToMove == record.playerColor ? 2 : 1)
        try? game.takeBack(plies)
        board.show(game)
        recordChanged()
    }

    public func flipBoard() { board.flip() }

    public func resign() {
        game.end(.resigned(winner: game.sideToMove.opposite))
        recordChanged()
    }

    // MARK: Notes

    public func addNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        try? store?.addNote(t, gameID: record.id)
        notes = (try? store?.notes(gameID: record.id)) ?? notes
    }

    // MARK: Persistence

    /// Called after every move and when the app deactivates or quits.
    public func save() {
        do { try store?.save(record, isOpen: !game.isOver); saveError = nil } catch { saveError = error.localizedDescription }
    }

    private func recordChanged() {
        record.uciMoves = game.uciMoves
        record.outcome = game.outcome
        record.updatedAt = .now
        updateMovable()
        save()
    }

    private func updateMovable() {
        board.movableSide = game.isOver ? nil : (record.mode == .analysis ? game.sideToMove : (game.sideToMove == record.playerColor ? game.sideToMove : nil))
    }
}
