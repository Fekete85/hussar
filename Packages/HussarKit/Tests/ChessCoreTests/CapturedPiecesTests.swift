import Foundation
import Testing
@testable import ChessCore

@Suite("Captured pieces and rematch")
struct CapturedPiecesTests {
    func play(_ sans: [String], fen: String = GameState.standardFEN) throws -> GameState {
        var g = try GameState(fen: fen)
        for s in sans { try g.play(san: s) }
        return g
    }

    @Test func fromTheMovesSortedWithBalance() throws {
        let g = try play(["e4", "e5", "Nf3", "Nc6", "Bc4", "Bc5", "c3", "Nf6", "d4", "exd4", "cxd4", "Bb4+", "Nc3", "Nxe4", "O-O", "Bxc3", "d5", "Bxb2"])
        let c = CapturedPieces.of(g)
        #expect(c.byWhite == [.pawn])
        #expect(c.byBlack == [.knight, .pawn, .pawn, .pawn])
        #expect(c.balance == -5)
        #expect(c.advantage(of: .black) == 5 && c.advantage(of: .white) == 0)
    }

    @Test func takebackRemovesTheCapture() throws {
        var g = try play(["e4", "d5", "exd5"])
        #expect(CapturedPieces.of(g).byWhite == [.pawn])
        try g.takeBack()
        #expect(CapturedPieces.of(g) == CapturedPieces())
    }

    @Test func promotionCountsInTheBalanceNotInTheTray() throws {
        let g = try play(["a8=Q"], fen: "7k/P7/8/8/8/8/8/K7 w - - 0 1")
        let c = CapturedPieces.of(g)
        #expect(c.balance == 9)
        // from a FEN the trays are inferred from the missing pieces of the standard set
        #expect(c.byWhite.count == 15 && c.byBlack.count == 14 && c.byBlack.first == .rook) // the new queen is on the board
    }

    @Test func puzzlePositionInfersMissingPieces() throws {
        let g = try GameState(fen: "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3")
        #expect(CapturedPieces.of(g) == CapturedPieces())
        let g2 = try GameState(fen: "r1bqkb1r/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PP1/RNBQKB1R w KQkq - 0 5")
        #expect(CapturedPieces.of(g2).byWhite == [.knight] && CapturedPieces.of(g2).byBlack == [.pawn])
    }

    @Test func rematchKeepsTheSettings() throws {
        var r = GameRecord(mode: .practice, uciMoves: ["e2e4"], playerColor: .white, opponentName: "Maia", opponentRating: 1200,
                           clock: ChessClock(initial: .seconds(900), increment: .seconds(10)), outcome: .resigned(winner: .black))
        r.adaptiveOpponent = false
        let same = r.rematch(swapColours: false, adaptiveRating: 1500)
        #expect(same.mode == .practice && same.playerColor == .white && same.opponentRating == 1200 && same.uciMoves.isEmpty)
        #expect(same.clock == ChessClock(initial: .seconds(900), increment: .seconds(10)) && same.outcome == nil && same.id != r.id)
        #expect(r.rematch(swapColours: true, adaptiveRating: 1500).playerColor == .black)
        r.adaptiveOpponent = true
        #expect(r.rematch(swapColours: false, adaptiveRating: 1500).opponentRating == 1500)
    }
}
