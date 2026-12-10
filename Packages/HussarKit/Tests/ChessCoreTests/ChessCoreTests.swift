import Foundation
import Testing
@testable import ChessCore

@Suite("Rules")
struct RulesTests {
    @Test func startPositionHasTwentyMoves() throws {
        let g = try GameState()
        #expect(g.legalUCIMoves.count == 20)
        #expect(g.sideToMove == .white)
        #expect(!g.inCheck)
    }

    @Test func scholarsMateIsCheckmate() throws {
        var g = try GameState()
        for san in ["e4", "e5", "Bc4", "Nc6", "Qh5", "Nf6", "Qxf7#"] { try g.play(san: san) }
        #expect(g.outcome == .checkmate(winner: .white))
        #expect(g.lastMove?.isMate == true)
        #expect(g.lastMove?.captured == BoardPiece(.pawn, .black))
        #expect(g.legalUCIMoves.isEmpty)
    }

    @Test func castlingMovesTheRook() throws {
        var g = try GameState(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
        let m = try g.play(uci: "e1g1")
        #expect(m.san == "O-O")
        #expect(m.rookFrom == Sq("h1") && m.rookTo == Sq("f1"))
        #expect(g.piece(at: Sq("f1")!) == BoardPiece(.rook, .white))
        let m2 = try g.play(uci: "e8c8")
        #expect(m2.san == "O-O-O")
        #expect(m2.rookFrom == Sq("a8") && m2.rookTo == Sq("d8"))
    }

    @Test func enPassantRemovesThePawnBehind() throws {
        var g = try GameState(fen: "4k3/8/8/8/3p4/8/4P3/4K3 w - - 0 1")
        try g.play(uci: "e2e4")
        let m = try g.play(uci: "d4e3")
        #expect(m.captured == BoardPiece(.pawn, .white))
        #expect(m.capturedSquare == Sq("e4"))
        #expect(g.piece(at: Sq("e4")!) == nil)
    }

    @Test func promotionNeedsAPieceAndRecordsIt() throws {
        var g = try GameState(fen: "8/P6k/8/8/8/8/8/K7 w - - 0 1")
        #expect(throws: ChessError.promotionRequired) { try g.play(from: Sq("a7")!, to: Sq("a8")!) }
        let m = try g.play(uci: "a7a8n")
        #expect(m.promotion == .knight)
        #expect(m.san.hasPrefix("a8=N"))
        #expect(g.piece(at: Sq("a8")!) == BoardPiece(.knight, .white))
        #expect(g.legalUCIMoves.allSatisfy { !$0.hasPrefix("a8") })
    }

    @Test func promotionMovesAreExpandedInUCIList() throws {
        let g = try GameState(fen: "8/P6k/8/8/8/8/8/K7 w - - 0 1")
        #expect(Set(g.legalUCIMoves.filter { $0.hasPrefix("a7a8") }) == ["a7a8q", "a7a8r", "a7a8b", "a7a8n"])
    }

    @Test func stalemate() throws {
        var g = try GameState(fen: "7k/5Q2/6K1/8/8/8/8/8 w - - 0 1")
        try g.play(uci: "f7f8") // not stalemate: Qf8+ is check
        #expect(g.outcome == nil || g.outcome == .checkmate(winner: .white))
        var s = try GameState(fen: "k7/8/1Q6/8/8/8/8/7K w - - 0 1")
        try s.play(uci: "h1g1") // a quiet king move leaves black without moves
        #expect(s.outcome == .stalemate)
        var t = try GameState(fen: "k7/8/2Q5/8/8/8/8/7K w - - 0 1")
        try t.play(uci: "c6b6")
        #expect(t.outcome == .stalemate)
    }

    @Test func threefoldRepetition() throws {
        var g = try GameState()
        for u in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"] { try g.play(uci: u) }
        #expect(g.outcome == .threefold)
    }

    @Test func insufficientMaterial() throws {
        var g = try GameState(fen: "8/8/8/4k3/8/8/3nK3/8 w - - 0 1")
        try g.play(uci: "e2d2")
        #expect(g.outcome == .insufficientMaterial)
    }

    @Test func illegalMovesAreRejected() throws {
        var g = try GameState()
        #expect(throws: ChessError.self) { try g.play(uci: "e2e5") }
        #expect(throws: ChessError.self) { try g.play(uci: "e7e5") } // wrong side
        #expect(throws: ChessError.self) { try g.play(san: "Ke2") }
    }

    @Test func checkFromFENIsDetected() throws {
        let g = try GameState(fen: "4k3/8/8/8/8/8/8/R3K2r w - - 0 1")
        #expect(g.inCheck)
        let h = try GameState(fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1")
        #expect(!h.inCheck)
    }

    @Test func takeBackRestoresThePosition() throws {
        var g = try GameState()
        try g.play(san: "e4"); try g.play(san: "e5")
        let fen = g.fen
        try g.play(san: "Nf3"); try g.play(san: "Nc6")
        try g.takeBack(2)
        #expect(g.fen == fen)
        #expect(g.moves.count == 2)
    }

    @Test func disambiguationInSAN() throws {
        var g = try GameState(fen: "4k3/8/8/8/8/8/K7/R6R w - - 0 1")
        let m = try g.play(uci: "a1d1")
        #expect(m.san == "Rad1")
    }
}

@Suite("SAN localization")
struct SANLocalizationTests {
    @Test(arguments: [
        ("Nf3", "Hf3"), ("Qxe5+", "Vxe5+"), ("Bb5", "Fb5"), ("Rad1", "Bad1"), ("Kxf2", "Kxf2"),
        ("e8=Q#", "e8=V#"), ("bxa8=N", "bxa8=H"), ("O-O-O", "O-O-O"), ("exd6", "exd6"), ("Bxb7", "Fxb7"),
    ])
    func englishToHungarian(pair: (String, String)) {
        #expect(SANLocalizer.display(pair.0, in: .hungarian) == pair.1)
        #expect(SANLocalizer.standardize(pair.1, from: .hungarian) == pair.0)
    }

    @Test func englishIsUnchanged() {
        #expect(SANLocalizer.display("Bxb7", in: .english) == "Bxb7")
    }

    @Test func typedHungarianMoveIsPlayable() throws {
        var g = try GameState()
        try g.play(san: SANLocalizer.standardize("Hf3", from: .hungarian))
        #expect(g.lastMove?.uci == "g1f3")
    }

    @Test func pieceNames() {
        #expect(PieceNames.name(.knight, .hungarian) == "huszár")
        #expect(PieceNames.colour(.black, .hungarian) == "sötét")
    }
}

@Suite("PGN")
struct PGNTests {
    @Test func roundTripMainLine() throws {
        var g = try GameState()
        for san in ["e4", "c5", "Nf3", "d6", "d4", "cxd4", "Nxd4", "Nf6", "Nc3", "a6", "Be3", "e5", "Nb3", "Be6", "f3", "Be7", "Qd2", "O-O", "O-O-O", "Nbd7"] {
            try g.play(san: san)
        }
        let text = PGN.export(g, tags: [("Event", "Test"), ("White", "Me"), ("Black", "Maia")])
        let doc = try PGN.parse(text)
        #expect(doc.game.uciMoves == g.uciMoves)
        #expect(doc.tags.first { $0.0 == "White" }?.1 == "Me")
        #expect(PGN.export(doc.game, tags: doc.tags) == text)
    }

    @Test func roundTripFromFENWithBlackToMove() throws {
        var g = try GameState(fen: "4k3/8/8/8/8/8/4P3/4K3 b - - 0 12")
        try g.play(uci: "e8d7"); try g.play(uci: "e2e4")
        let text = PGN.export(g)
        #expect(text.contains("12... Kd7 13. e4"))
        let doc = try PGN.parse(text)
        #expect(doc.game.startFEN == g.startFEN)
        #expect(doc.game.uciMoves == g.uciMoves)
    }

    @Test func parsesCommentsVariationsAndNAGs() throws {
        let text = """
        [Event "Casual"]
        [Result "1-0"]

        1. e4 {best by test} e5 2. Nf3 (2. f4 exf4 (2... d5)) Nc6 $1 3. Bb5 a6 1-0
        """
        let doc = try PGN.parse(text)
        #expect(doc.game.sanMoves == ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6"])
        #expect(doc.result == "1-0")
        #expect(doc.game.outcome?.winner == .white)
    }

    @Test func mateResultIsExported() throws {
        var g = try GameState()
        for san in ["f3", "e5", "g4", "Qh4#"] { try g.play(san: san) }
        #expect(PGN.export(g).contains("Qh4# 0-1"))
    }

    @Test func badMoveThrows() {
        #expect(throws: ChessError.self) { try PGN.parse("1. e4 e5 2. Ke3 Ke6 3. Qh7 *") }
    }
}

@Suite("Clock and resume")
struct ClockTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func runsAndAddsIncrement() {
        var c = ChessClock(initial: .seconds(600), increment: .seconds(5))
        c.start(.white, at: t0)
        #expect(c.remaining(.white, at: t0 + 10) == .seconds(590))
        c.moveMade(by: .white, at: t0 + 10)
        #expect(c.remaining(.white, at: t0 + 100) == .seconds(595))
        #expect(c.remaining(.black, at: t0 + 30) == .seconds(580))
    }

    @Test func pauseFreezesTimeAcrossARelaunch() throws {
        var c = ChessClock(initial: .seconds(300))
        c.start(.white, at: t0)
        c.moveMade(by: .white, at: t0 + 20)
        c.pause(at: t0 + 50) // black used 30 s, then the app was quit
        #expect(c.isPaused)
        // persisted and restored hours later
        let data = try JSONEncoder().encode(c)
        var restored = try JSONDecoder().decode(ChessClock.self, from: data)
        #expect(restored.remaining(.black, at: t0 + 10_000) == .seconds(270))
        restored.resume(at: t0 + 10_000)
        #expect(restored.running == .black)
        #expect(restored.remaining(.black, at: t0 + 10_010) == .seconds(260))
        #expect(restored.remaining(.white, at: t0 + 10_010) == .seconds(280))
    }

    @Test func flagFalls() {
        var c = ChessClock(initial: .seconds(60))
        c.start(.white, at: t0)
        #expect(c.flagged(at: t0 + 59) == nil)
        #expect(c.flagged(at: t0 + 61) == .white)
        #expect(c.remaining(.white, at: t0 + 100) == .zero)
    }

    @Test func clockText() {
        #expect(Duration.seconds(605).clockText == "10:05")
        #expect(Duration.seconds(3725).clockText == "1:02:05")
        #expect(Duration.milliseconds(9_400).clockText == "0:09.4")
    }

    @Test func gameRecordRestoresStateAndOutcome() throws {
        var rec = GameRecord(mode: .practice, uciMoves: ["e2e4", "e7e5"], clock: ChessClock(initial: .seconds(600)))
        rec.outcome = .resigned(winner: .black)
        let data = try JSONEncoder().encode(rec)
        let back = try JSONDecoder().decode(GameRecord.self, from: data)
        let state = try back.state()
        #expect(state.sanMoves == ["e4", "e5"])
        #expect(state.outcome == .resigned(winner: .black))
        #expect(back == rec)
    }
}
