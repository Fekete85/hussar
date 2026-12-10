import Foundation
import ChessCore

/// Plays one puzzle: the opponent's first move is made, then the solver must find each move.
/// Any mating move is accepted where the solution mates (as on Lichess).
public struct PuzzleSession: Sendable {
    public enum Result: Sendable, Equatable { case inProgress, solved, failed }
    public let puzzle: Puzzle
    public private(set) var game: GameState
    public private(set) var step = 1           // index into puzzle.moves of the solver's next move
    public private(set) var result: Result = .inProgress
    public private(set) var mistakes = 0
    /// The solver's colour.
    public let solver: PieceColor

    public init(_ puzzle: Puzzle) throws {
        self.puzzle = puzzle
        var g = try GameState(fen: puzzle.fen)
        guard let first = puzzle.moves.first else { throw TrainingError.badPuzzle }
        try g.play(uci: first)
        game = g
        solver = g.sideToMove
    }

    /// A card built from the owner's own mistake: the position is already the solver's turn.
    public init(fen: String, solution: [String], id: String) throws {
        let g = try GameState(fen: fen)
        puzzle = Puzzle(id: id, fen: fen, moves: [""] + solution, rating: 0, themes: [])
        game = g; solver = g.sideToMove
    }

    public var expected: String? { step < puzzle.moves.count ? puzzle.moves[step] : nil }

    /// Tries the solver's move. Returns the opponent's reply (UCI) if one follows.
    @discardableResult
    public mutating func attempt(_ uci: String) -> (correct: Bool, reply: String?) {
        guard result == .inProgress, let want = expected else { return (false, nil) }
        var probe = game
        guard let played = try? probe.play(uci: uci) else { return (false, nil) }
        let isLast = step == puzzle.moves.count - 1
        guard uci == want || (played.isMate && isLast) else {
            mistakes += 1
            result = .failed
            return (false, nil)
        }
        game = probe
        step += 1
        guard step < puzzle.moves.count else { result = .solved; return (true, nil) }
        let reply = puzzle.moves[step]
        _ = try? game.play(uci: reply)
        step += 1
        if step >= puzzle.moves.count { result = .solved }
        return (true, reply)
    }

    /// Shows the rest of the solution (after a failure the owner can step through it).
    public var remainingSolution: [String] { Array(puzzle.moves.dropFirst(step)) }
}
