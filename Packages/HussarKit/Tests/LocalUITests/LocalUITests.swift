import Foundation
import Testing
@testable import LocalUI
import ChessCore
import Engine

@Suite("Learn hints")
struct HintTests {
    func analysis(_ uci: String, _ score: EngineLine.Score) -> EngineAnalysis {
        EngineAnalysis(bestMove: uci, lines: [EngineLine(multipv: 1, depth: 14, score: score, pv: [uci])])
    }

    @Test func mateHint() throws {
        let g = try GameState(fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
        let h = try #require(Hint.make(game: g, analysis: analysis("a1a8", .mate(1))))
        #expect(h.kind == .mate)
        #expect(h.piece == .rook && h.from == Sq("a1") && h.to == Sq("a8"))
        #expect(h.san == "Ra8#")
        #expect(h.tier == 1)
    }

    @Test func winMaterialHint() throws {
        var g = try GameState()
        for s in ["e4", "d5"] { try g.play(san: s) }
        let h = try #require(Hint.make(game: g, analysis: analysis("e4d5", .cp(40))))
        #expect(h.kind == .goodMove) // pawn takes pawn at +0.4 is not "winning material"
        var g2 = try GameState()
        for s in ["e4", "e5", "Nf3", "Nc6", "Bc4", "Nd4"] { try g2.play(san: s) }
        let h2 = try #require(Hint.make(game: g2, analysis: analysis("f3d4", .cp(250))))
        #expect(h2.kind == .winMaterial)
    }

    @Test func defendAndCheckHints() throws {
        let g = try GameState(fen: "4k3/8/8/8/8/8/3q4/4K2R w K - 0 1")
        let h = try #require(Hint.make(game: g, analysis: analysis("e1d2", .cp(-600))))
        #expect(h.kind == .winMaterial) // the king takes the queen
        let c = try GameState(fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1")
        let hc = try #require(Hint.make(game: c, analysis: analysis("a1a8", .cp(30))))
        #expect(hc.kind == .check)
    }
}

@Suite("Adaptive rating")
struct RatingTests {
    @Test func eloUpdate() {
        #expect(PlayerRating.updated(1000, opponent: 1000, score: 1) == 1016)
        #expect(PlayerRating.updated(1000, opponent: 1000, score: 0) == 984)
        #expect(PlayerRating.updated(1000, opponent: 1400, score: 1) > 1025)
        #expect(PlayerRating.updated(1000, opponent: 600, score: 0.5) < 1000)
    }

    @MainActor @Test func newGameChoiceBuildsTheRecord() {
        var c = NewGameChoice()
        c.mode = .practice; c.side = .black; c.adaptive = false; c.rating = 1450; c.clock = .rapid
        let r = c.record()
        #expect(r.mode == .practice && r.playerColor == .black && r.opponentRating == 1450)
        #expect(r.clock?.initial == .seconds(900) && r.clock?.increment == .seconds(10))
        c.mode = .learn
        #expect(c.record().clock == nil)
    }
}
