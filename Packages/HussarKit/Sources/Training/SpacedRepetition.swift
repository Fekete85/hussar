import Foundation

/// SM-2-style scheduling for training cards (missed puzzles, retried mistakes).
public enum SpacedRepetition {
    public enum Grade: Int, Sendable { case again = 0, hard = 3, good = 4, easy = 5 }

    public struct State: Sendable, Equatable {
        public var intervalDays: Double
        public var ease: Double
        public var reps: Int
        public var lapses: Int
        public var due: Date
        public init(intervalDays: Double = 0, ease: Double = 2.5, reps: Int = 0, lapses: Int = 0, due: Date) {
            self.intervalDays = intervalDays; self.ease = ease; self.reps = reps; self.lapses = lapses; self.due = due
        }
    }

    /// Daily queue limit.
    public static let dailyLimit = 20

    /// The grade from how the puzzle went: wrong → again; slow → hard; normal → good; fast → easy.
    public static func grade(solved: Bool, seconds: Double) -> Grade {
        guard solved else { return .again }
        return seconds > 90 ? .hard : seconds < 15 ? .easy : .good
    }

    public static func review(_ s: State, grade: Grade, now: Date) -> State {
        var n = s
        if grade == .again {
            n.lapses += 1; n.reps = 0; n.intervalDays = 1
            n.ease = max(1.3, s.ease - 0.2)
        } else {
            n.reps += 1
            switch n.reps {
            case 1: n.intervalDays = 1
            case 2: n.intervalDays = 3
            default: n.intervalDays = (s.intervalDays * s.ease).rounded()
            }
            if grade == .hard { n.intervalDays = max(1, (n.intervalDays * 0.6).rounded()) }
            if grade == .easy { n.intervalDays = (n.intervalDays * 1.3).rounded() }
            let q = Double(grade.rawValue)
            n.ease = max(1.3, s.ease + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02)))
        }
        n.due = now.addingTimeInterval(n.intervalDays * 86_400)
        return n
    }
}
