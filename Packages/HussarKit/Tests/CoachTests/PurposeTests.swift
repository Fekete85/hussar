import Foundation
import Testing
@testable import Coach
import ChessCore
import Engine

// MARK: - Unit cases: one aim each (no engine)

struct AimCase: CustomTestStringConvertible, Sendable {
    let name: String
    let fen: String
    let line: [String]
    let expect: @Sendable (Aim) -> Bool
    var testDescription: String { name }
}

let aimCases: [AimCase] = [
    .init(name: "develop + centre", fen: GameState.standardFEN, line: ["g1f3"], expect: { if case .develop(.knight) = $0 { true } else { false } }),
    .init(name: "centre pawn", fen: GameState.standardFEN, line: ["e2e4"], expect: { if case .centre(let s) = $0 { s.contains(Sq("e4")!) } else { false } }),
    .init(name: "castle", fen: "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4", line: ["e1g1"], expect: { $0 == .castle(kingside: true) }),
    .init(name: "win a free queen", fen: "rnb1kbnr/pppp1ppp/8/4p3/4P3/5N1q/PPPP1PPP/RNBQKB1R w KQkq - 0 3", line: ["g2h3"],
          expect: { $0 == .capture(.queen, Sq("h3")!, trade: false) }),
    .init(name: "trade knights", fen: "r1bqkbnr/pppp1ppp/8/4p3/3nP3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 4", line: ["f3d4"],
          expect: { $0 == .capture(.knight, Sq("d4")!, trade: true) }),
    .init(name: "knight fork", fen: "r3k2r/ppp2ppp/8/3N4/8/8/PPP2PPP/R3K2R w KQkq - 0 1", line: ["d5c7"],
          expect: { if case .fork(_, let s) = $0 { s.contains(Sq("a8")!) && s.contains(Sq("e8")!) } else { false } }),
    .init(name: "pin to the king", fen: "4k3/8/2n5/8/8/8/8/4KB2 w - - 0 1", line: ["f1b5"],
          expect: { $0 == .pin(.knight, Sq("c6")!, behind: .king, Sq("e8")!) }),
    .init(name: "threaten mate", fen: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR w KQkq - 2 3", line: ["d1h5"],
          expect: { if case .threatenMate(let san, _, _, _) = $0 { san == "Qxf7#" } else { false } }),
    .init(name: "stop the mate threat", fen: "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3", line: ["g7g6"],
          expect: { if case .stopMate(let san, _, _, _) = $0 { san == "Qxf7#" } else { false } }),
    .init(name: "attack the queen", fen: "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3", line: ["g7g6"],
          expect: { $0 == .attack(.queen, Sq("h5")!) }),
    .init(name: "rescue an attacked knight", fen: "rnbqkb1r/pppp1ppp/8/4p3/4n3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 0 1", line: ["e4f6"],
          expect: { $0 == .rescue(.knight) }),
    .init(name: "defend the e4 pawn", fen: "rnbqkb1r/pppp1ppp/5n2/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR w KQkq - 2 3", line: ["d2d3"],
          expect: { $0 == .defend(.pawn, Sq("e4")!) }),
    .init(name: "rook to the open file", fen: "r4rk1/pp3ppp/2p5/8/8/2P5/PP3PPP/R4RK1 w - - 0 1", line: ["a1d1"], expect: { $0 == .openFile(.rook, open: true) }),
    .init(name: "passed pawn", fen: "4k3/8/8/2p5/3P4/8/8/4K3 w - - 0 1", line: ["d4c5"], expect: { $0 == .passedPawn(Sq("c5")!) }),
    .init(name: "promotion", fen: "8/4P1k1/8/8/8/8/6K1/8 w - - 0 1", line: ["e7e8q"], expect: { $0 == .promote(.queen) }),
    .init(name: "escape check", fen: "4k3/8/8/8/8/8/3q4/4K3 w - - 0 1", line: ["e1d2"], expect: { $0 == .escapeCheck }),
    .init(name: "mate", fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", line: ["a1a8"], expect: { $0 == .mate }),
    .init(name: "discovered attack", fen: "4k3/8/8/8/4q3/8/4N3/4RK2 w - - 0 1", line: ["e2g3"],
          expect: { $0 == .discovered(by: .rook, Sq("e1")!, target: .queen, Sq("e4")!) }),
    .init(name: "prepares d4", fen: "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4", line: ["c2c3", "g8f6", "d2d4"],
          expect: { if case .prepares(let m) = $0 { m.san == "d4" } else { false } }),
]

@Suite("Move purpose")
struct PurposeUnitTests {
    @Test(arguments: aimCases)
    func aim(_ c: AimCase) throws {
        let g = try GameState(fen: c.fen)
        let p = try #require(MovePurpose.of(c.line, in: g))
        #expect(p.aims.contains(where: c.expect), "aims: \(p.aims)")
        // every aim's template passes the validator in both languages
        var after = g; _ = try after.play(uci: c.line[0])
        let why = try #require(WhyFacts.theirs(before: g, played: c.line[0], player: g.sideToMove.opposite))
        for lang in NotationLanguage.allCases {
            let mineWhy = try #require(WhyFacts.mine(before: g, played: c.line[0], bestLine: c.line, replyLine: Array(c.line.dropFirst()), drop: 0))
            for (f, text) in [(why, PurposeTemplates.why(why, lang)), (mineWhy, PurposeTemplates.why(mineWhy, lang))] {
                #expect(GroundingValidator.validate(text, facts: f, language: lang) == [], "\(text)")
            }
        }
    }

    @Test func ownershipWordsInHungarian() throws {
        let g = try GameState(fen: "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3")
        let f = try #require(WhyFacts.theirs(before: g, played: "g7g6", player: .white))
        let hu = PurposeTemplates.why(f, .hungarian)
        #expect(hu.contains("a h5-ös vezéredet"), "\(hu)")   // the white queen is the owner's
        #expect(GroundingValidator.validate("Az ellenfeled g6 lépése támadja az ellenfél h5-ös vezérét, és kivédi a mattfenyegetést.", facts: f, language: .hungarian)
            .contains("owner of queen on h5"))
    }
}

// MARK: - Fixture positions with Stockfish (E3, E4, E5)

struct CoachPosition: CustomTestStringConvertible, Sendable {
    let name: String
    let fen: String
    /// A weaker move to explain ("Why my move?" with a refutation).
    var weaker: String? = nil
    /// Expected number of hint candidates: 1 = a single good move, 2 = at least two.
    var candidates: Int? = nil
    var testDescription: String { name }
}

let coachPositions: [CoachPosition] = [
    .init(name: "start", fen: GameState.standardFEN, candidates: 2),
    .init(name: "after 1.e4", fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1", candidates: 2),
    .init(name: "Italian", fen: "r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4"),
    .init(name: "Ruy Lopez, Black", fen: "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3"),
    .init(name: "Scholar's threat", fen: "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3", weaker: "g8f6"),
    .init(name: "Queen's Gambit Declined", fen: "rnbqkb1r/ppp2ppp/4pn2/3p4/2PP4/2N5/PP2PPPP/R1BQKBNR w KQkq - 2 4"),
    .init(name: "Sicilian", fen: "rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2"),
    .init(name: "French", fen: "rnbqkbnr/ppp2ppp/4p3/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3"),
    .init(name: "Caro-Kann", fen: "rnbqkbnr/pp2pppp/2p5/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3"),
    .init(name: "London, Black", fen: "rnbqkb1r/ppp1pppp/5n2/3p4/3P1B2/5N2/PPP1PPPP/RN1QKB1R b KQkq - 3 3"),
    .init(name: "Fried Liver danger", fen: "r1bqkb1r/pppp1ppp/2n2n2/4p1N1/2B1P3/8/PPPP1PPP/RNBQK2R b KQkq - 5 4", weaker: "h7h6"),
    .init(name: "knight trade", fen: "r1bqkbnr/pppp1ppp/8/4p3/3nP3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 4"),
    .init(name: "free queen", fen: "rnb1kbnr/pppp1ppp/8/4p3/4P3/5N1q/PPPP1PPP/RNBQKB1R w KQkq - 0 3", candidates: 1),
    .init(name: "knight fork", fen: "r3k2r/ppp2ppp/8/3N4/8/8/PPP2PPP/R3K2R w KQkq - 0 1"),
    .init(name: "back-rank mate", fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", candidates: 1),
    .init(name: "Petrov-like", fen: "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3"),
    .init(name: "king and pawn", fen: "8/8/8/4k3/8/8/4P3/4K3 w - - 0 1"),
    .init(name: "rook ending", fen: "8/5k2/8/8/8/8/1R3PK1/r7 w - - 0 1"),
    .init(name: "passed pawn", fen: "8/5pk1/8/3P4/8/8/5PK1/8 w - - 0 1"),
    .init(name: "queen taken with check", fen: "rnb1kbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBqKBNR w KQkq - 0 3", candidates: 1),
    .init(name: "defend e4", fen: "rnbqkb1r/pppp1ppp/5n2/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR w KQkq - 2 3", weaker: "g1e2"),
    .init(name: "castled middlegame", fen: "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2PP1N2/PP3PPP/RNBQ1RK1 w - - 0 7"),
    .init(name: "open files", fen: "r4rk1/pp3ppp/2p5/8/8/2P5/PP3PPP/R4RK1 w - - 0 1"),
    .init(name: "promotion", fen: "8/4P1k1/8/8/8/8/6K1/8 w - - 0 1"),
    .init(name: "in check from the queen", fen: "4k3/8/8/8/8/8/3q4/4K3 w - - 0 1", weaker: "e1f1", candidates: 1),
    .init(name: "discovered attack", fen: "4k3/8/8/8/4q3/8/4N3/4RK2 w - - 0 1"),
    .init(name: "mate threat on f2", fen: "rnb1k1nr/pppp1ppp/8/2b1p3/2B1P2q/8/PPPP1PPP/RNBQK1NR w KQkq - 0 1", weaker: "b1c3"),
    .init(name: "Queen's pawn middlegame", fen: "r2q1rk1/pp2bppp/2n1pn2/3p4/3P4/2NBPN2/PP3PPP/R2Q1RK1 w - - 0 10"),
    .init(name: "Semi-Slav, Black", fen: "r1bqkb1r/pp3ppp/2n1pn2/2pp4/3P4/2PBPN2/PP3PPP/RNBQK2R b KQkq - 1 6"),
    .init(name: "queen against king", fen: "8/8/8/4k3/8/8/8/3QK3 w - - 0 1"),
    .init(name: "Italian with d3", fen: "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/3P1N2/PPP2PPP/RNBQK2R w KQkq - 1 5"),
    .init(name: "hanging bishop", fen: "rn1qkbnr/ppp1pppp/8/3p4/6b1/5N1P/PPPPPPP1/RNBQKB1R b KQkq - 0 3", weaker: "e7e6"),
]

/// Results shared by the counting assertions (filled by the parameterised test).
actor CoachTally {
    static let shared = CoachTally()
    var purposes = 0, plans = 0, refutations = 0
    func add(purpose: Bool, plan: Bool, refutation: Bool) { purposes += purpose ? 1 : 0; plans += plan ? 1 : 0; refutations += refutation ? 1 : 0 }
}

@Suite("Coach fixtures (Stockfish)", .enabled(if: hasStockfish), .serialized)
struct CoachFixtureTests {
    static let engine = StockfishEngine(executable: stockfishPath, threads: 1)

    func valid(_ text: String, _ f: some GroundingFacts, _ lang: NotationLanguage, _ label: String) -> Bool {
        let errs = GroundingValidator.validate(text, facts: f, language: lang)
        print("FIXTURE \(label) \(lang.rawValue) [validator \(errs.isEmpty ? "PASS" : "FAIL \(errs)")]: \(text)")
        return errs.isEmpty
    }

    @Test(arguments: coachPositions)
    func position(_ c: CoachPosition) async throws {
        let sf = Self.engine
        let g = try GameState(fen: c.fen)
        let a = try await sf.analyse(g, depth: 12, multipv: 3)
        let best = try #require(a.best?.pv)
        // E3: candidates
        let cands = Candidate.select(in: g, analysis: a)
        #expect(cands.first?.rank == .best)
        if c.candidates == 1 { #expect(cands.count == 1, "\(cands.map(\.move.san))") }
        if c.candidates == 2 { #expect(cands.count >= 2, "\(cands.map(\.move.san))") }
        let hint = HintFacts(game: g, candidates: cands)
        for lang in NotationLanguage.allCases { #expect(valid(PurposeTemplates.hint(hint, lang), hint, lang, "\(c.name) hint")) }

        // E4: plan
        var planOK = false
        if let plan = PlanFacts.build(game: g, pv: best) {
            planOK = NotationLanguage.allCases.allSatisfy { valid(PurposeTemplates.plan(plan, $0), plan, $0, "\(c.name) plan") }
            #expect(planOK)
        }

        // E5: why the best move – a purpose, never only "it was the best move"
        var after = g; try after.play(uci: best[0])
        let reply = try await sf.analyse(after, depth: 12).best?.pv ?? []
        let why = try #require(WhyFacts.mine(before: g, played: best[0], bestLine: best, replyLine: reply, drop: 0))
        let hasPurpose = { if case .moves = why.purpose.headline { false } else { true } }()
        for lang in NotationLanguage.allCases {
            let t = PurposeTemplates.why(why, lang)
            #expect(valid(t, why, lang, "\(c.name) why-best"))
            #expect(!t.lowercased().contains("best move") && !t.contains("legjobb lépés"))
        }
        // "Why that move?" about the same move, as if the opponent played it
        let theirs = try #require(WhyFacts.theirs(before: g, played: best[0], player: g.sideToMove.opposite))
        for lang in NotationLanguage.allCases { #expect(valid(PurposeTemplates.why(theirs, lang), theirs, lang, "\(c.name) why-theirs")) }

        // E5: a weaker move names the refutation
        var refuted = false
        if let w = c.weaker {
            var wa = g; try wa.play(uci: w)
            let b = try await sf.analyse(wa, depth: 12)
            let drop = (a.best?.expectedScore ?? 0.5) - (1 - (b.best?.expectedScore ?? 0.5))
            let f = try #require(WhyFacts.mine(before: g, played: w, bestLine: best, replyLine: b.best?.pv ?? [], drop: drop))
            #expect(f.severity != nil, "drop \(drop)")
            if let r = f.reply {
                for lang in NotationLanguage.allCases {
                    let t = PurposeTemplates.why(f, lang)
                    #expect(valid(t, f, lang, "\(c.name) why-weaker"))
                    #expect(t.contains(SANLocalizer.display(r.move.san, in: lang)))
                }
                refuted = f.severity != nil
            }
        }
        await CoachTally.shared.add(purpose: hasPurpose, plan: planOK, refutation: refuted)
    }

    @Test(.timeLimit(.minutes(1))) func totals() async throws {
        // runs after the parameterised test (suite is serialized, declaration order)
        let t = CoachTally.shared
        let (p, pl, r) = (await t.purposes, await t.plans, await t.refutations)
        print("FIXTURE TOTALS: \(coachPositions.count) positions, \(p) best moves with a purpose, \(pl) plans PASS (EN+HU), \(r) weaker moves with a refutation")
        #expect(coachPositions.count + aimCases.count >= 30)
        #expect(p >= 15)
        #expect(pl >= 10)
        #expect(r >= 5)
    }
}
