import Foundation

/// A two-sided chess clock as a value. Time is always passed in, so it is deterministic in tests.
/// Local games pause it when the app goes to the background or quits; it resumes on demand.
public struct ChessClock: Codable, Sendable, Equatable {
    public let initial: Duration
    public let increment: Duration
    public private(set) var remaining: [PieceColor: Duration]
    /// The side whose time is running, or nil when stopped/paused.
    public private(set) var running: PieceColor?
    /// The side that will run when resumed after a pause.
    public private(set) var pausedSide: PieceColor?
    private var runningSince: Date?

    public init(initial: Duration, increment: Duration = .zero) {
        self.initial = initial
        self.increment = increment
        remaining = [.white: initial, .black: initial]
    }

    public func remaining(_ side: PieceColor, at now: Date) -> Duration {
        var r = remaining[side]!
        if running == side, let since = runningSince {
            r -= .seconds(now.timeIntervalSince(since))
        }
        return max(r, .zero)
    }

    /// The side whose flag has fallen, if any.
    public func flagged(at now: Date) -> PieceColor? {
        PieceColor.allCases.first { remaining($0, at: now) <= .zero }
    }

    /// Starts the clock for `side` (first move of the game, or after a resume).
    public mutating func start(_ side: PieceColor, at now: Date) {
        settle(at: now)
        running = side; pausedSide = nil; runningSince = now
    }

    /// Called after `side` completed a move: adds the increment and starts the opponent's time.
    public mutating func moveMade(by side: PieceColor, at now: Date) {
        settle(at: now)
        remaining[side]! += increment
        running = side.opposite; runningSince = now
    }

    public mutating func pause(at now: Date) {
        guard let side = running else { return }
        settle(at: now)
        pausedSide = side; running = nil; runningSince = nil
    }

    public mutating func resume(at now: Date) {
        guard running == nil, let side = pausedSide else { return }
        start(side, at: now)
    }

    public var isPaused: Bool { running == nil && pausedSide != nil }

    private mutating func settle(at now: Date) {
        if let side = running, let since = runningSince {
            remaining[side] = max(remaining[side]! - .seconds(now.timeIntervalSince(since)), .zero)
            runningSince = now
        }
    }
}

public extension Duration {
    /// "m:ss" below an hour, "h:mm:ss" above; tenths under 10 s.
    var clockText: String {
        let total = Double(components.seconds) + Double(components.attoseconds) / 1e18
        if total < 10 { return String(format: "0:%04.1f", max(total, 0)) }
        let s = Int(total.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
