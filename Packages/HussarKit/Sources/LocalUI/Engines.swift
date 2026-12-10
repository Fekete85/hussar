import Foundation
import Maia
import Engine
import Coach
import Training

/// The local AI services. Never handed to online code (ADR-0005).
@MainActor
public final class Engines {
    public let maia: MaiaEngine?
    public let stockfish: StockfishEngine?
    /// The bundled puzzle and opening database.
    public let puzzles: PuzzleStore?
    public private(set) lazy var openings: OpeningBook? = puzzles.map(OpeningBook.init)
    /// UI tests: no "thinking" pause.
    public let fastOpponent: Bool
    /// `-noLLM`: templates only (UI tests, offline checks).
    public let llmDisabledByLaunch: Bool

    public init(maia: MaiaEngine?, stockfish: StockfishEngine?, puzzles: PuzzleStore? = nil, fastOpponent: Bool = false, llmDisabledByLaunch: Bool = false) {
        self.maia = maia; self.stockfish = stockfish; self.puzzles = puzzles
        self.fastOpponent = fastOpponent; self.llmDisabledByLaunch = llmDisabledByLaunch
    }

    /// The coach with the current LLM settings (Settings → Coach).
    public var coach: CoachService {
        let s = LLMPreferences.load()
        return CoachService(transport: s.enabled && !llmDisabledByLaunch ? LMStudioTransport(settings: s) : nil)
    }

    /// The models bundled in the app (Resources/Maia3.mlmodelc, MacOS/stockfish).
    public static func bundled(arguments: [String] = ProcessInfo.processInfo.arguments) -> Engines {
        let maia = Bundle.main.url(forResource: "Maia3", withExtension: "mlmodelc").flatMap { try? MaiaEngine(modelURL: $0) }
        return Engines(maia: maia, stockfish: StockfishEngine.bundled(), puzzles: PuzzleStore.bundled(), fastOpponent: arguments.contains("-fastOpponent"),
                       llmDisabledByLaunch: arguments.contains("-noLLM"))
    }

    /// App went to the background: stop Stockfish (it restarts on the next request).
    public func pause() {
        guard let sf = stockfish else { return }
        Task { await sf.shutdown() }
    }
}

/// The owner's playing strength estimate (Elo-like), used for the adaptive opponent.
public enum PlayerRating {
    static let key = "playerRating"
    public static let minimum = 600, maximum = 2600
    /// UI tests use their own, emptied domain so they never touch the owner's rating.
    nonisolated(unsafe) public static var defaults: UserDefaults = .standard

    public static func useTestStorage() {
        let suite = "hu.fekete.hussar.uitest"
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite) ?? .standard
    }

    public static var current: Int {
        get { let v = defaults.integer(forKey: key); return v == 0 ? 1000 : v }
        set { defaults.set(min(max(newValue, minimum), maximum), forKey: key) }
    }

    /// Maia plays slightly above the owner.
    public static var adaptiveOpponent: Int { min(max(current + 100, minimum), maximum) }

    /// Elo update after a game vs an opponent of `opponent` rating; score 1 / 0.5 / 0.
    public static func updated(_ rating: Int, opponent: Int, score: Double, k: Double = 32) -> Int {
        let expected = 1 / (1 + pow(10, Double(opponent - rating) / 400))
        return Int((Double(rating) + k * (score - expected)).rounded())
    }
}

/// LLM settings in UserDefaults (edited in Settings).
public enum LLMPreferences {
    public static let enabledKey = "llmEnabled", endpointKey = "llmEndpoint", modelKey = "llmModel"
    public static func load() -> LLMSettings {
        var s = LLMSettings()
        let d = UserDefaults.standard
        if d.object(forKey: enabledKey) != nil { s.enabled = d.bool(forKey: enabledKey) }
        if let e = d.string(forKey: endpointKey), let u = URL(string: e) { s.endpoint = u }
        if let m = d.string(forKey: modelKey), !m.isEmpty { s.model = m }
        return s
    }
}
