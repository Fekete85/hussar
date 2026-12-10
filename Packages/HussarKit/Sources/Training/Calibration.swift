import Foundation

/// The starting level from onboarding: a self-assessment prior plus 5 calibration puzzles.
public enum Calibration {
    public enum Experience: String, Sendable, CaseIterable { case newcomer, casual, regular }
    public static let puzzleRatings = [700, 900, 1100, 1300, 1500]

    public static func prior(_ e: Experience) -> Int {
        switch e { case .newcomer: 700; case .casual: 1000; case .regular: 1300 }
    }

    /// Elo-style updates against each puzzle's rating (K large: few data points).
    public static func estimate(prior: Int, results: [(puzzleRating: Int, solved: Bool)]) -> Int {
        var r = Double(prior)
        for x in results {
            let expected = 1 / (1 + pow(10, (Double(x.puzzleRating) - r) / 400))
            r += 120 * ((x.solved ? 1 : 0) - expected)
        }
        return min(max(Int(r.rounded()), 600), 2400)
    }
}
