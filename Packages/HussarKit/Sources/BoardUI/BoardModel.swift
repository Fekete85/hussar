import Foundation
import Observation
import ChessCore

/// An arrow drawn on the board (hints, analysis, coach).
public struct BoardArrow: Hashable, Identifiable, Sendable {
    public enum Style: Sendable { case hint, best, threat, alternative, alternative2 }
    public let from: Sq
    public let to: Sq
    public let style: Style
    /// A number badge at the arrow's start (hint candidates ①②③), so colour is not the only cue.
    public let number: Int?
    public var id: String { "\(from)\(to)\(style)" }
    public init(from: Sq, to: Sq, style: Style, number: Int? = nil) { self.from = from; self.to = to; self.style = style; self.number = number }
}

/// View state of a board. The owner of the game (a controller) decides what is legal and calls
/// `apply(_:)` / `sync(_:)`; the board only reports requests through `onMoveRequest`.
@MainActor
@Observable
public final class BoardModel {
    /// A piece with a stable identity, so SwiftUI can animate it from square to square.
    public struct Item: Identifiable, Equatable, Sendable {
        public let id: Int
        public var piece: BoardPiece
        public var square: Sq
    }

    public private(set) var items: [Item] = []
    public var orientation: PieceColor = .white
    public var showCoordinates = true
    /// Which side the user may move (nil = nobody, e.g. while the opponent thinks or in review).
    public var movableSide: PieceColor?
    public private(set) var selected: Sq?
    public private(set) var targets: [Sq] = []
    public private(set) var lastMove: (from: Sq, to: Sq)?
    public private(set) var checkSquare: Sq?
    public private(set) var captures: [CaptureEffect] = []
    public var arrows: [BoardArrow] = []
    /// The captured-pieces trays are shown (BoardWithTrays): captures fly into them.
    public var showsTrays = false
    /// What the trays show; a newly captured piece fades in there when its flight lands.
    public private(set) var trays = CapturedPieces()
    /// Duration of the capture flight into the tray.
    public static let flightSeconds = 0.45
    /// A promotion waiting for the piece choice.
    public private(set) var pendingPromotion: (from: Sq, to: Sq, color: PieceColor)?
    /// Bumped on an illegal drop, so the view can give gentle feedback.
    public private(set) var rejectCount = 0

    /// Legal targets for a piece on a square (from the controller's `GameState`).
    public var legalTargets: (Sq) -> [Sq] = { _ in [] }
    public var isPromotion: (Sq, Sq) -> Bool = { _, _ in false }
    /// Called when the user makes a legal move; the controller plays it and calls `apply`.
    public var onMoveRequest: (Sq, Sq, PieceKind?) -> Void = { _, _, _ in }

    private var nextID = 0

    public init() {}

    public func piece(at sq: Sq) -> BoardPiece? { items.first { $0.square == sq }?.piece }

    // MARK: Updating from the game

    /// Shows a position with new identities where needed: pieces that can be matched to the
    /// current ones keep their identity (so takebacks and flips glide instead of popping).
    public func sync(_ pieces: [Sq: BoardPiece], lastMove: (Sq, Sq)? = nil, check: Sq? = nil) {
        var remaining = items
        var result: [Item] = []
        var unmatched: [(Sq, BoardPiece)] = []
        for (sq, p) in pieces {
            if let i = remaining.firstIndex(where: { $0.square == sq && $0.piece == p }) {
                result.append(remaining.remove(at: i))
            } else {
                unmatched.append((sq, p))
            }
        }
        // nearest same piece for the rest (greedy by distance)
        var pairs: [(dist: Int, oldIndex: Int, newIndex: Int)] = []
        for (ni, (sq, p)) in unmatched.enumerated() {
            for (oi, old) in remaining.enumerated() where old.piece == p {
                pairs.append((Self.distance(sq, old.square), oi, ni))
            }
        }
        var usedOld = Set<Int>(), usedNew = Set<Int>()
        for pair in pairs.sorted(by: { $0.dist < $1.dist }) where !usedOld.contains(pair.oldIndex) && !usedNew.contains(pair.newIndex) {
            var item = remaining[pair.oldIndex]
            item.square = unmatched[pair.newIndex].0
            result.append(item)
            usedOld.insert(pair.oldIndex); usedNew.insert(pair.newIndex)
        }
        for (ni, (sq, p)) in unmatched.enumerated() where !usedNew.contains(ni) {
            result.append(Item(id: newID(), piece: p, square: sq))
        }
        items = result.sorted { $0.id < $1.id }
        self.lastMove = lastMove.map { (from: $0.0, to: $0.1) }
        checkSquare = check
        clearSelection()
    }

    /// Applies a move that was just played, moving exactly the pieces involved.
    public func apply(_ move: PlayedMove, checkSquare: Sq?) {
        // The mover is on `from`, or already on `to` when the user dropped it there.
        let moverID = items.first(where: { $0.square == move.from })?.id
            ?? items.first(where: { $0.square == move.to && $0.piece == move.piece })?.id
        if let cs = move.capturedSquare { items.removeAll { $0.square == cs && $0.id != moverID } }
        if let i = items.firstIndex(where: { $0.id == moverID }) {
            items[i].square = move.to
            if let promo = move.promotion { items[i].piece = BoardPiece(promo, move.piece.color) }
        }
        if let rf = move.rookFrom, let rt = move.rookTo, let r = items.firstIndex(where: { $0.square == rf }) {
            items[r].square = rt
        }
        lastMove = (move.from, move.to)
        self.checkSquare = checkSquare
        clearSelection()
        if let victim = move.captured, let sq = move.capturedSquare {
            let fx = CaptureEffect(id: newID(), piece: victim, square: sq, fromSquare: move.from)
            captures.append(fx)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                self?.captures.removeAll { $0.id == fx.id }
            }
        }
        Sounds.play(for: move)
    }

    /// A captured piece's farewell animation (drawn by the view, removed after it finished).
    public struct CaptureEffect: Identifiable, Equatable, Sendable {
        public let id: Int
        public let piece: BoardPiece
        public let square: Sq
        /// Where the capturing piece came from (the victim is knocked away from it).
        public let fromSquare: Sq
    }

    // MARK: User input

    /// A click on a square: select, move, or reselect.
    public func tap(_ sq: Sq) {
        if pendingPromotion != nil { return }
        if let from = selected, targets.contains(sq) {
            request(from: from, to: sq)
            return
        }
        if let p = piece(at: sq), p.color == movableSide, sq != selected {
            selected = sq
            targets = legalTargets(sq)
        } else {
            clearSelection()
        }
    }

    /// The start of a drag on a square. Returns whether the piece there may be dragged.
    public func beginDrag(at sq: Sq) -> Bool {
        guard pendingPromotion == nil, let p = piece(at: sq), p.color == movableSide else { return false }
        selected = sq
        targets = legalTargets(sq)
        return true
    }

    /// The end of a drag. Returns true if the drop was a legal move (the piece stays there).
    @discardableResult
    public func drop(from: Sq, on sq: Sq?) -> Bool {
        guard let sq, sq != from else { return false }
        guard legalTargets(from).contains(sq) else {
            rejectCount += 1
            clearSelection()
            return false
        }
        // Put the piece where it was dropped right away, so it does not fly back and forth.
        if !isPromotion(from, sq), items.contains(where: { $0.square == from }) {
            items.removeAll { $0.square == sq }
            if let j = items.firstIndex(where: { $0.square == from }) { items[j].square = sq }
        }
        request(from: from, to: sq)
        return true
    }

    public func choosePromotion(_ kind: PieceKind?) {
        guard let p = pendingPromotion else { return }
        pendingPromotion = nil
        if let kind { onMoveRequest(p.from, p.to, kind) } else { clearSelection() }
    }

    public func flip() { orientation = orientation.opposite }

    public func clearSelection() { selected = nil; targets = [] }

    private func request(from: Sq, to: Sq) {
        if isPromotion(from, to), let p = piece(at: from) {
            pendingPromotion = (from, to, p.color)
            targets = []
        } else {
            onMoveRequest(from, to, nil)
        }
    }

    /// One update per move (written only on change: @Observable notifies on every write, and a
    /// second layout pass when a flight lands would cost frames).
    func setTrays(_ t: CapturedPieces) { if trays != t { trays = t } }

    private func newID() -> Int { nextID += 1; return nextID }

    private static func distance(_ a: Sq, _ b: Sq) -> Int { max(abs(a.file - b.file), abs(a.rank - b.rank)) }
}

public extension BoardModel {
    /// Convenience: show a `GameState` (used after load, takeback or a non-animated change).
    func show(_ game: GameState) {
        setTrays(CapturedPieces.of(game))
        legalTargets = { [game] in game.legalTargets(from: $0) }
        isPromotion = { [game] in game.isPromotion(from: $0, to: $1) }
        sync(game.pieces, lastMove: game.lastMove.map { ($0.from, $0.to) }, check: Self.checkSquare(in: game))
    }

    /// Convenience: animate the last move of `game` (after the controller played it).
    func animateLastMove(of game: GameState) {
        legalTargets = { [game] in game.legalTargets(from: $0) }
        isPromotion = { [game] in game.isPromotion(from: $0, to: $1) }
        guard let m = game.lastMove else { return show(game) }
        setTrays(CapturedPieces.of(game))
        apply(m, checkSquare: Self.checkSquare(in: game))
        // safety net: if anything diverged (should not happen), resync without losing identities
        let shown = Dictionary(uniqueKeysWithValues: items.map { ($0.square, $0.piece) })
        if shown != game.pieces { sync(game.pieces, lastMove: (m.from, m.to), check: Self.checkSquare(in: game)) }
    }

    static func checkSquare(in game: GameState) -> Sq? {
        guard game.inCheck else { return nil }
        return game.pieces.first { $0.value == BoardPiece(.king, game.sideToMove) }?.key
    }
}
