import Foundation
import ChessCore

/// One analysed line.
public struct EngineLine: Sendable, Equatable {
    /// Score from the side to move's point of view.
    public enum Score: Sendable, Equatable, Comparable {
        case cp(Int)
        case mate(Int) // > 0: side to move mates in n; < 0: gets mated in n
        /// Centipawns with mates mapped to ±(100 000 − n), for comparisons and drops.
        public var centipawns: Int {
            switch self { case .cp(let c): c; case .mate(let m): m > 0 ? 100_000 - m : -100_000 - m }
        }
        public static func < (a: Score, b: Score) -> Bool { a.centipawns < b.centipawns }
        /// Win probability of the side to move, Lichess formula (0…1).
        public var winProbability: Double {
            switch self {
            case .mate(let m): m > 0 ? 1 : 0
            case .cp(let c): 1 / (1 + exp(-0.00368208 * Double(c)))
            }
        }
    }
    public let multipv: Int
    public let depth: Int
    public let score: Score
    public let pv: [String]   // UCI
    /// Win/draw/loss per mille for the side to move (UCI_ShowWDL), when reported.
    public let wdl: (win: Int, draw: Int, loss: Int)?
    public init(multipv: Int, depth: Int, score: Score, pv: [String], wdl: (win: Int, draw: Int, loss: Int)? = nil) {
        self.multipv = multipv; self.depth = depth; self.score = score; self.pv = pv; self.wdl = wdl
    }
    /// Expected score (0…1) for the side to move: from WDL when present, else from the score.
    public var expectedScore: Double {
        if let w = wdl { return (Double(w.win) + Double(w.draw) / 2) / 1000 }
        return score.winProbability
    }
    public static func == (a: EngineLine, b: EngineLine) -> Bool {
        a.multipv == b.multipv && a.depth == b.depth && a.score == b.score && a.pv == b.pv
            && a.wdl?.win == b.wdl?.win && a.wdl?.draw == b.wdl?.draw && a.wdl?.loss == b.wdl?.loss
    }
}

public struct EngineAnalysis: Sendable, Equatable {
    public let bestMove: String?
    public let lines: [EngineLine]  // multipv order
    public init(bestMove: String?, lines: [EngineLine]) { self.bestMove = bestMove; self.lines = lines }
    public var best: EngineLine? { lines.first }
}

/// Stockfish over UCI in a subprocess (ADR-0001). One search at a time; the process starts lazily
/// and can be stopped while the app is inactive.
public actor StockfishEngine {
    public let executable: URL
    private var process: Process?
    private var input: FileHandle?
    private var buffer: [String] = []
    private var waiter: CheckedContinuation<String?, Never>?
    private var ended = true
    private var generation = 0
    private let threads: Int
    private let hashMB: Int

    public init(executable: URL, threads: Int = 4, hashMB: Int = 128) {
        self.executable = executable; self.threads = threads; self.hashMB = hashMB
    }

    /// The bundled engine: Contents/MacOS/stockfish (copied and signed by the app build).
    public static func bundled() -> StockfishEngine? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/MacOS/stockfish")
        return FileManager.default.isExecutableFile(atPath: url.path) ? StockfishEngine(executable: url) : nil
    }

    public var isRunning: Bool { process?.isRunning == true }

    public func start() async throws {
        if isRunning { return }
        let p = Process()
        p.executableURL = executable
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = FileHandle.nullDevice
        try p.run()
        process = p; input = inPipe.fileHandleForWriting
        let handle = outPipe.fileHandleForReading
        buffer = []; ended = false; generation += 1
        let gen = generation
        Task.detached { [weak self] in
            do { for try await line in handle.bytes.lines { await self?.receive(line, gen) } } catch {}
            await self?.receive(nil, gen)
        }
        send("uci"); _ = try await read(until: "uciok")
        send("setoption name Threads value \(threads)")
        send("setoption name Hash value \(hashMB)")
        send("setoption name UCI_ShowWDL value true")
        send("isready"); _ = try await read(until: "readyok")
    }

    /// Stops the process (app inactive); the next request restarts it.
    public func shutdown() {
        guard let p = process else { return }
        send("quit")
        if p.isRunning { p.terminate() }
        process = nil; input = nil
        generation += 1; buffer = []; ended = true
        if let w = waiter { waiter = nil; w.resume(returning: nil) }
    }

    public func newGame() async throws {
        try await start()
        send("ucinewgame"); send("isready"); _ = try await read(until: "readyok")
    }

    /// Analyses the position after `moves` from `fen`.
    public func analyse(fen: String, moves: [String] = [], depth: Int? = 14, movetime: Int? = nil, multipv: Int = 1) async throws -> EngineAnalysis {
        try await start()
        send("setoption name MultiPV value \(multipv)")
        send("position fen \(fen)" + (moves.isEmpty ? "" : " moves " + moves.joined(separator: " ")))
        var go = "go"
        if let depth { go += " depth \(depth)" }
        if let movetime { go += " movetime \(movetime)" }
        send(go)
        let output = try await read(until: "bestmove")
        return Self.parse(output, multipv: multipv)
    }

    public func analyse(_ game: GameState, depth: Int = 14, multipv: Int = 1) async throws -> EngineAnalysis {
        try await analyse(fen: game.startFEN, moves: game.uciMoves, depth: depth, multipv: multipv)
    }

    // MARK: Private

    private func send(_ s: String) {
        input?.write(Data((s + "\n").utf8))
    }

    private func receive(_ line: String?, _ gen: Int) {
        guard gen == generation else { return } // output of a process that was shut down
        if let w = waiter { waiter = nil; w.resume(returning: line); if line == nil { ended = true }; return }
        if let line { buffer.append(line) } else { ended = true }
    }

    private func nextLine() async -> String? {
        if !buffer.isEmpty { return buffer.removeFirst() }
        if ended { return nil }
        return await withCheckedContinuation { waiter = $0 }
    }

    private func read(until prefix: String) async throws -> [String] {
        var out: [String] = []
        while true {
            guard let line = await nextLine() else { throw EngineError.terminated }
            out.append(line)
            if line.hasPrefix(prefix) { return out }
        }
    }

    /// Parses "info … multipv k … score cp|mate n … pv …" lines; keeps the deepest per multipv.
    static func parse(_ output: [String], multipv: Int) -> EngineAnalysis {
        var best: [Int: EngineLine] = [:]
        var bestMove: String?
        for line in output {
            let t = line.split(separator: " ").map(String.init)
            if t.first == "bestmove" { bestMove = t.count > 1 && t[1] != "(none)" ? t[1] : nil; continue }
            guard t.first == "info", let si = t.firstIndex(of: "score"), si + 2 < t.count, let pvi = t.firstIndex(of: "pv") else { continue }
            if t.contains("lowerbound") || t.contains("upperbound") { continue }
            let mpv = t.firstIndex(of: "multipv").flatMap { Int(t[$0 + 1]) } ?? 1
            let depth = t.firstIndex(of: "depth").flatMap { Int(t[$0 + 1]) } ?? 0
            guard let v = Int(t[si + 2]) else { continue }
            let score: EngineLine.Score = t[si + 1] == "mate" ? .mate(v) : .cp(v)
            var wdl: (Int, Int, Int)?
            if let wi = t.firstIndex(of: "wdl"), wi + 3 < t.count, let w = Int(t[wi + 1]), let d = Int(t[wi + 2]), let l = Int(t[wi + 3]) {
                wdl = (w, d, l)
            }
            let l = EngineLine(multipv: mpv, depth: depth, score: score, pv: Array(t[(pvi + 1)...]), wdl: wdl)
            if (best[mpv]?.depth ?? -1) <= depth { best[mpv] = l }
        }
        return EngineAnalysis(bestMove: bestMove, lines: (1...max(1, multipv)).compactMap { best[$0] })
    }
}

public enum EngineError: Error { case notRunning, terminated }
