import Foundation
import Testing
@testable import Engine
import ChessCore

let stockfishURL: URL = {
    if let p = ProcessInfo.processInfo.environment["HUSSAR_MODELS"] { return URL(fileURLWithPath: p).appending(path: "stockfish") }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../../Models/stockfish").standardized
}()

@Suite("UCI parsing")
struct UCIParsingTests {
    @Test func parsesMultiPVAndMates() {
        let out = [
            "info depth 10 seldepth 12 multipv 1 score cp 35 nodes 1 pv e2e4 e7e5",
            "info depth 10 seldepth 12 multipv 2 score cp 20 nodes 1 pv d2d4",
            "info depth 11 seldepth 13 multipv 1 score mate 3 wdl 1000 0 0 nodes 1 pv d1h5 g7g6 h5f7",
            "info depth 11 multipv 2 score cp 10 upperbound nodes 1 pv c2c4",
            "bestmove d1h5 ponder g7g6",
        ]
        let a = StockfishEngine.parse(out, multipv: 2)
        #expect(a.bestMove == "d1h5")
        #expect(a.lines.count == 2)
        #expect(a.lines[0].score == .mate(3))
        #expect(a.lines[1].score == .cp(20))
        #expect(a.lines[0].expectedScore == 1)
        #expect(EngineLine.Score.mate(-2).centipawns < EngineLine.Score.cp(-900).centipawns)
        #expect(abs(EngineLine.Score.cp(0).winProbability - 0.5) < 1e-9)
    }
}

@Suite("Stockfish integration", .enabled(if: FileManager.default.isExecutableFile(atPath: stockfishURL.path)))
struct StockfishIntegrationTests {
    @Test func findsMateAndAnswersOverUCI() async throws {
        let sf = StockfishEngine(executable: stockfishURL, threads: 2)
        let a = try await sf.analyse(fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", depth: 10)
        #expect(a.bestMove == "a1a8")
        #expect(a.best?.score == .mate(1))
        let b = try await sf.analyse(fen: GameState.standardFEN, moves: ["e2e4", "e7e5"], depth: 10, multipv: 3)
        #expect(b.lines.count == 3)
        await sf.shutdown()
        #expect(await sf.isRunning == false)
        // restarts on demand
        let c = try await sf.analyse(fen: "8/8/8/4k3/8/8/8/3QK3 w - - 0 1", depth: 12)
        // Stockfish normalises centipawns (100 ≈ 50 % win chance): KQ vs K shows a mate or several hundred
        #expect((c.best?.score.centipawns ?? 0) > 300)
        await sf.shutdown()
    }
}
