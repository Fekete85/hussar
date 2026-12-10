import Foundation
import Testing
@testable import Coach
import ChessCore

/// ≥ 40 positions with known motifs (GOAL §7). `move` nil = a position motif.
struct MotifCase: CustomTestStringConvertible, Sendable {
    let name: String
    let fen: String
    let move: String?
    let check: @Sendable (GameState, [Motif]) -> Bool
    var testDescription: String { name }
}

func has(_ kind: Motif.Kind, _ side: PieceColor, _ squares: [String] = []) -> @Sendable (GameState, [Motif]) -> Bool {
    { _, motifs in motifs.contains { m in m.kind == kind && m.side == side && squares.allSatisfy { m.squares.contains(Sq($0)!) } } }
}
func hasNo(_ kind: Motif.Kind) -> @Sendable (GameState, [Motif]) -> Bool { { _, motifs in !motifs.contains { $0.kind == kind } } }

let hangingCases: [MotifCase] = [
    .init(name: "hanging: undefended knight on a file", fen: "4k3/8/8/3n4/8/8/8/3QK3 w - - 0 1", move: nil, check: has(.hanging, .black, ["d5"])),
    .init(name: "hanging: rook attacked by a knight", fen: "4k3/8/8/8/8/1n6/8/R3K3 b - - 0 1", move: nil, check: has(.hanging, .white, ["a1"])),
    .init(name: "hanging: defended knight attacked by a pawn", fen: "4k3/8/5p2/4N3/3P4/8/8/4K3 w - - 0 1", move: nil, check: has(.hanging, .white, ["e5"])),
    .init(name: "hanging: none – equal trade is defended", fen: "4k3/8/5n2/8/4N3/3P4/8/4K3 w - - 0 1", move: nil, check: { g, _ in MotifDetector.hanging(g.pieces, color: .white).isEmpty }),
    .init(name: "hanging: defended queen attacked by a rook", fen: "4k3/8/8/8/4r3/8/4Q3/4K3 w - - 0 1", move: nil, check: has(.hanging, .white, ["e2"])),
    .init(name: "hanging: bishops facing each other", fen: "4k3/8/8/2b5/8/4B3/8/4K3 w - - 0 1", move: nil, check: { g, _ in
        !MotifDetector.hanging(g.pieces, color: .white).isEmpty && !MotifDetector.hanging(g.pieces, color: .black).isEmpty }),
    .init(name: "hanging: pawns facing each other", fen: "4k3/8/8/3p4/4P3/8/8/4K3 b - - 0 1", move: nil, check: has(.hanging, .white, ["e4"])),
    .init(name: "hanging: the king is never hanging", fen: "4k3/8/8/8/8/8/3q4/4K3 w - - 0 1", move: nil, check: { g, _ in
        MotifDetector.hanging(g.pieces, color: .white).isEmpty && MotifDetector.hanging(g.pieces, color: .black).contains { $0.squares == [Sq("d2")!] } }),
]

let forkCases: [MotifCase] = [
    .init(name: "fork: knight on king and rook", fen: "r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1", move: "d5c7", check: has(.fork, .white, ["c7", "a8", "e8"])),
    .init(name: "fork: pawn on knight and bishop", fen: "4k3/8/8/2n1b3/8/3P4/8/4K3 w - - 0 1", move: "d3d4", check: has(.fork, .white, ["d4", "c5", "e5"])),
    .init(name: "fork: queen check and rook", fen: "r3k3/8/8/8/8/8/8/3QK3 w - - 0 1", move: "d1a4", check: has(.fork, .white, ["a4", "a8", "e8"])),
    .init(name: "fork: rook on two loose pieces", fen: "4k3/1n4b1/8/8/8/8/8/3RK3 w - - 0 1", move: "d1d7", check: has(.fork, .white, ["d7", "b7", "g7"])),
    .init(name: "fork: bishop on rook and knight", fen: "4k3/8/6n1/1r6/8/8/4B3/4K3 w - - 0 1", move: "e2d3", check: has(.fork, .white, ["d3", "b5", "g6"])),
    .init(name: "fork: none – a quiet developing move", fen: "4k3/8/8/8/8/8/8/1N2K3 w - - 0 1", move: "b1c3", check: hasNo(.fork)),
    .init(name: "fork: black pawn on knight and bishop", fen: "4k3/8/3p4/8/2N1B3/8/8/4K3 b - - 0 1", move: "d6d5", check: has(.fork, .black, ["d5", "c4", "e4"])),
    .init(name: "fork: knight on queen and rook", fen: "4k3/8/2q1r3/8/8/5N2/8/6K1 w - - 0 1", move: "f3d4", check: has(.fork, .white, ["d4", "c6", "e6"])),
]

let pinCases: [MotifCase] = [
    .init(name: "pin: bishop pins knight to king", fen: "4k3/8/2n5/8/8/8/8/4KB2 w - - 0 1", move: "f1b5", check: has(.pin, .white, ["b5", "c6", "e8"])),
    .init(name: "pin: rook pins knight to queen", fen: "3qk3/8/8/3n4/8/8/8/R3K3 w - - 0 1", move: "a1d1", check: has(.pin, .white, ["d1", "d5", "d8"])),
    .init(name: "pin: black bishop pins knight to king", fen: "4kb2/8/8/8/8/2N5/8/4K3 b - - 0 1", move: "f8b4", check: has(.pin, .black, ["b4", "c3", "e1"])),
    .init(name: "pin: rook pins bishop to king on the rank", fen: "r3k3/8/8/8/8/8/8/2B1K3 b - - 0 1", move: "a8a1", check: has(.pin, .black, ["a1", "c1", "e1"])),
    .init(name: "pin: not when the front piece is worth more", fen: "3nk3/8/8/3q4/8/8/8/R3K3 w - - 0 1", move: "a1d1", check: hasNo(.pin)),
]

let skewerCases: [MotifCase] = [
    .init(name: "skewer: rook through queen to knight", fen: "3nk3/8/8/3q4/8/8/8/R3K3 w - - 0 1", move: "a1d1", check: has(.skewer, .white, ["d1", "d5", "d8"])),
    .init(name: "skewer: check through the king to a rook", fen: "8/8/8/1k3r2/8/8/8/R3K3 w - - 0 1", move: "a1a5", check: has(.skewer, .white, ["a5", "b5", "f5"])),
    .init(name: "skewer: bishop through queen to rook", fen: "r3k3/8/8/3q4/8/8/8/4KB2 w - - 0 1", move: "f1g2", check: has(.skewer, .white, ["g2", "d5", "a8"])),
    .init(name: "skewer: black rook through queen to rook", fen: "4k2r/8/8/8/8/8/R5Q1/4K3 b - - 0 1", move: "h8h2", check: has(.skewer, .black, ["h2", "g2", "a2"])),
    .init(name: "skewer: not when a pawn is behind", fen: "3pk3/8/8/3q4/8/8/8/R3K3 w - - 0 1", move: "a1d1", check: hasNo(.skewer)),
]

let discoveredCases: [MotifCase] = [
    .init(name: "discovered: knight unmasks rook on queen", fen: "4k3/8/8/8/4q3/8/4N3/4R1K1 w - - 0 1", move: "e2c3", check: has(.discoveredAttack, .white, ["e1", "e4"])),
    .init(name: "discovered: bishop unmasks rook check", fen: "4k3/8/8/8/8/8/4B3/4R1K1 w - - 0 1", move: "e2b5", check: has(.discoveredAttack, .white, ["e1", "e8"])),
    .init(name: "discovered: pawn unmasks bishop on rook", fen: "4k3/8/8/5r2/8/8/2P5/1B4K1 w - - 0 1", move: "c2c3", check: has(.discoveredAttack, .white, ["b1", "f5"])),
    .init(name: "discovered: black knight unmasks rook on queen", fen: "4k3/4r3/4n3/8/8/8/8/4Q1K1 b - - 0 1", move: "e6c5", check: has(.discoveredAttack, .black, ["e7", "e1"])),
    .init(name: "discovered: none – the attack was already there", fen: "4k3/8/8/8/4q3/8/8/4R1K1 w - - 0 1", move: "g1f1", check: hasNo(.discoveredAttack)),
]

let mateThreatCases: [MotifCase] = [
    .init(name: "mate threat: rook to the back rank", fen: "6k1/5ppp/8/8/8/8/1R6/6K1 w - - 0 1", move: "b2b1", check: has(.mateThreat, .white)),
    .init(name: "mate threat: queen and bishop on f7", fen: "rnbqkbnr/pppp1ppp/8/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR w KQkq - 2 3", move: "d1h5", check: { _, ms in
        ms.contains { $0.kind == .mateThreat && $0.side == .white && $0.move == "h5f7" } }),
    .init(name: "mate threat: black rook to the e-file", fen: "1r4k1/8/8/8/8/8/5PPP/6K1 b - - 0 1", move: "b8e8", check: { _, ms in
        ms.contains { $0.kind == .mateThreat && $0.side == .black && $0.move == "e8e1" } }),
    .init(name: "mate threat: none", fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1", move: "e1d2", check: hasNo(.mateThreat)),
]

let backRankCases: [MotifCase] = [
    .init(name: "back rank: boxed king vs a rook", fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", move: nil, check: { g, _ in MotifDetector.backRankWeakness(g.pieces, color: .black) != nil }),
    .init(name: "back rank: luft on h6", fen: "6k1/5pp1/7p/8/8/8/8/R5K1 w - - 0 1", move: nil, check: { g, _ in MotifDetector.backRankWeakness(g.pieces, color: .black) == nil }),
    .init(name: "back rank: no heavy piece to exploit it", fen: "6k1/5ppp/8/8/8/8/8/6K1 w - - 0 1", move: nil, check: { g, _ in MotifDetector.backRankWeakness(g.pieces, color: .black) == nil }),
    .init(name: "back rank: white boxed in", fen: "r5k1/8/8/8/8/8/5PPP/6K1 w - - 0 1", move: nil, check: { g, _ in MotifDetector.backRankWeakness(g.pieces, color: .white) != nil }),
]

let materialCases: [MotifCase] = [
    .init(name: "material: queen captured", fen: "4k3/8/8/3q4/8/8/8/3QK3 w - - 0 1", move: "d1d5", check: { _, ms in
        ms.contains { $0.kind == .materialChange && $0.side == .white && $0.amount == 9 } }),
    .init(name: "material: pawn captured by black", fen: "4k3/8/8/3p4/4P3/8/8/4K3 b - - 0 1", move: "d5e4", check: { _, ms in
        ms.contains { $0.kind == .materialChange && $0.side == .black && $0.amount == 1 } }),
    .init(name: "material: quiet move changes nothing", fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1", move: "a1a2", check: hasNo(.materialChange)),
]

let allMotifCases = hangingCases + forkCases + pinCases + skewerCases + discoveredCases + mateThreatCases + backRankCases + materialCases

@Suite("Motif detector fixtures")
struct MotifFixtureTests {
    @Test func fixtureHasAtLeastFortyPositions() { #expect(allMotifCases.count >= 40) }

    @Test(arguments: allMotifCases)
    func motif(_ c: MotifCase) throws {
        let g = try GameState(fen: c.fen)
        // a position case looks at the position motifs of both sides
        let motifs = c.move.map { MotifDetector.motifs(of: $0, in: g) }
            ?? PieceColor.allCases.flatMap { MotifDetector.hanging(g.pieces, color: $0) + MotifDetector.linesOfAttack(g.pieces, by: $0) }
        if let mv = c.move { #expect(g.legalUCIMoves.contains(mv), "fixture move \(mv) must be legal") }
        #expect(c.check(g, motifs), "motifs: \(motifs.map { "\($0.kind) \($0.side) \($0.squares)" })")
    }
}
