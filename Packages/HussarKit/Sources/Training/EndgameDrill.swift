import Foundation
import ChessCore

/// Basic endgame drills against Stockfish (GOAL §4): the owner has the extra material.
public struct EndgameDrill: Sendable, Identifiable, Equatable {
    public enum Goal: Sendable, Equatable { case mate, promote }
    public let id: String
    public let fen: String
    public let goal: Goal
    /// Moves the owner may use before the drill counts as failed.
    public let moveBudget: Int

    public static let all: [EndgameDrill] = [
        EndgameDrill(id: "kq-k", fen: "8/8/8/4k3/8/8/8/3QK3 w - - 0 1", goal: .mate, moveBudget: 15),
        EndgameDrill(id: "kr-k", fen: "8/8/4k3/8/8/8/8/R3K3 w - - 0 1", goal: .mate, moveBudget: 25),
        // checked with Stockfish 19 (depth 22): all clearly winning for white
        EndgameDrill(id: "kp-k-tempo", fen: "8/8/4k3/8/4K3/8/4P3/8 w - - 0 1", goal: .promote, moveBudget: 15),
        EndgameDrill(id: "kp-k-key-square", fen: "8/4k3/8/4K3/8/4P3/8/8 w - - 0 1", goal: .promote, moveBudget: 15),
        EndgameDrill(id: "kp-k-sixth-rank", fen: "4k3/8/4K3/8/4P3/8/8/8 w - - 0 1", goal: .promote, moveBudget: 12),
    ]

    /// Has the owner (white) reached the goal in `game`?
    public func reached(_ game: GameState) -> Bool {
        switch goal {
        case .mate: return game.outcome == .checkmate(winner: .white)
        case .promote:
            return game.moves.contains { $0.piece.color == .white && $0.promotion != nil } && game.outcome != .stalemate
        }
    }

    /// Failed: a draw, lost material that makes the goal impossible, or out of moves.
    public func failed(_ game: GameState) -> Bool {
        if reached(game) { return false }
        if game.isOver { return true }
        let whiteMoves = game.moves.filter { $0.piece.color == .white }.count
        if whiteMoves >= moveBudget { return true }
        let white = game.pieces.values.filter { $0.color == .white && $0.kind != .king }
        return white.isEmpty
    }
}
