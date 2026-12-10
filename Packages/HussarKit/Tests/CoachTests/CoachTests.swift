import Foundation
import Testing
@testable import Coach
import ChessCore
import Engine

let modelsDir: URL = {
    if let p = ProcessInfo.processInfo.environment["HUSSAR_MODELS"] { return URL(fileURLWithPath: p) }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../../Models").standardized
}()
let stockfishPath = modelsDir.appending(path: "stockfish")
let hasStockfish = FileManager.default.isExecutableFile(atPath: stockfishPath.path)

func fixtureGame() throws -> GameState {
    let url = try #require(Bundle.module.url(forResource: "blackburne-shilling", withExtension: "pgn", subdirectory: "Fixtures"))
    return try PGN.parse(String(contentsOf: url, encoding: .utf8)).game
}

/// Facts for a known position: 1.e4 e5 2.Nf3 Nc6 3.Bc4 Nd4 4.Nxe5? Qg5 – the knight on e5 hangs to …Qxg2 ideas.
func sampleFacts() throws -> FactSet {
    var g = try GameState()
    for s in ["e4", "e5", "Nf3", "Nc6", "Bc4", "Nd4"] { try g.play(san: s) }
    return try #require(FactSet.build(before: g, played: "f3e5", best: "f3d4", reply: "d8g5", severity: .mistake))
}

@Suite("Grounding validator")
struct ValidatorTests {
    @Test func acceptsGroundedTexts() throws {
        let f = try sampleFacts()
        let en = "Nxe5 was a mistake: after Qg5 your knight on e5 is attacked. Nxd4 was better, it wins your opponent's knight on d4."
        #expect(GroundingValidator.validate(en, facts: f, language: .english) == [])
        let hu = "A Hxe5 hiba volt: a Vg5 után az e5-ös huszárod veszélyben van. A Hxd4 jobb lett volna, leütötte volna az ellenfél huszárját (d4)."
        #expect(GroundingValidator.validate(hu, facts: f, language: .hungarian) == [])
    }

    @Test func rejectsInventedSquaresMovesNumbersAndPieces() throws {
        let f = try sampleFacts()
        func errs(_ t: String, _ l: NotationLanguage = .english) -> [String] { GroundingValidator.validate(t, facts: f, language: l) }
        #expect(errs("Nxe5 was a mistake because it lets your opponent play Bb4 and pin your knight on c3.").contains { $0.hasPrefix("move") })
        #expect(errs("Nxe5 was a mistake because your opponent's queen can go to h4 and attack everything.").contains("square h4"))
        #expect(errs("Nxe5 was a mistake, it costs about 3 points of advantage in the position.").contains("number"))
        #expect(errs("Nxe5 was a mistake because it moved your rook to e5 instead of the knight.").contains("rook on e5"))
        #expect(errs("Ez rossz volt, mert a fehér vezér támad, és a Hxe5 után minden elveszett.", .hungarian).contains("term fehér/fekete"))
        #expect(errs("Too short.").contains("too short"))
    }

    @Test func rejectsWrongOwnership() throws {
        let f = try sampleFacts()
        // the queen on g5 is always the opponent's – "your queen on g5" is wrong
        #expect(GroundingValidator.validate("Nxe5 was a mistake; after Qg5 your queen on g5 attacks the knight on e5.", facts: f, language: .english)
            .contains("owner of queen on g5"))
        #expect(GroundingValidator.validate("A Hxe5 hiba volt, mert a Vg5 után a g5-ös vezéred támadja az e5-ös huszárt.", facts: f, language: .hungarian)
            .contains("owner of queen on g5"))
        // the knight on d4 is the opponent's; a white knight is there only after the unplayed Nxd4
        #expect(GroundingValidator.validate("A Hxe5 után az ellenfél vezére a Vg5 lépéssel ingyen leüthette a d4-es huszárod. Jobb lett volna a Hxd4.", facts: f, language: .hungarian)
            .contains("owner of knight on d4"))
        // and the reverse: the knight on f3 is the player's
        #expect(GroundingValidator.validate("Nxe5 was a mistake; your opponent's knight on f3 should have taken on d4 with Nxd4.", facts: f, language: .english)
            .contains("owner of knight on f3"))
    }
}

/// Replays canned LLM answers (recorded from LM Studio) – no live LLM in the test suite.
struct RecordedTransport: LLMTransport {
    let answers: [String]
    let counter = Counter()
    final class Counter: @unchecked Sendable { var n = 0 }
    func complete(system: String, user: String) async throws -> String {
        defer { counter.n += 1 }
        guard counter.n < answers.count else { throw CoachError.badResponse }
        return answers[counter.n]
    }
}

@Suite("Coach service")
struct CoachServiceTests {
    @Test func usesAGroundedLLMAnswer() async throws {
        let f = try sampleFacts()
        let good = "Nxe5 was a mistake: after Qg5 your knight on e5 is attacked. Nxd4 was better, it wins your opponent's knight on d4."
        let e = await CoachService(transport: RecordedTransport(answers: [good])).explain(f, language: .english)
        #expect(e.source == .llm && e.text == good && e.rejected.isEmpty)
    }

    @Test func retriesOnceThenFallsBackToTheTemplate() async throws {
        let f = try sampleFacts()
        let bad = "Nxe5 was a mistake because your opponent can play Bb4 and win 3 pawns on c3."
        let e = await CoachService(transport: RecordedTransport(answers: [bad, bad])).explain(f, language: .hungarian)
        #expect(e.source == .template)
        #expect(e.rejected.count == 2)
        #expect(GroundingValidator.validate(e.text, facts: f, language: .hungarian) == [])
    }

    @Test func noLLMMeansTemplates() async throws {
        let f = try sampleFacts()
        let e = await CoachService(transport: nil).explain(f, language: .english)
        #expect(e.source == .template)
        #expect(e.text.hasPrefix("Nxe5 was a mistake"))
    }

    @Test func unreachableLMStudioFallsBack() async throws {
        var s = LLMSettings(); s.endpoint = URL(string: "http://127.0.0.1:9/v1")! // nothing listens on port 9
        let f = try sampleFacts()
        let e = await CoachService(transport: LMStudioTransport(settings: s)).explain(f, language: .english)
        #expect(e.source == .template)
        #expect(await LMStudioTransport(settings: s).check() == false)
    }

    @Test func promptCarriesLocalizedFactsWithoutScores() throws {
        let f = try sampleFacts()
        let hu = Prompt.user(f, .hungarian)
        #expect(hu.contains("Hxe5") && hu.contains("huszár") && hu.contains("világos"))
        #expect(!hu.contains("cp") && !hu.contains("0."))
    }
}

@Suite("Review (Stockfish)", .enabled(if: hasStockfish))
struct ReviewTests {
    @Test func findsTheBlundersAndEveryTemplatePassesTheValidator() async throws {
        let g = try fixtureGame()
        let sf = StockfishEngine(executable: stockfishPath, threads: 1) // one thread: deterministic search
        let items = try await Review.run(g, player: .white, engine: sf, depth: 12)
        await sf.shutdown()
        #expect(!items.isEmpty)
        let ranked = Review.ranked(items)
        #expect(ranked.first?.facts.severity == .blunder)
        #expect(items.allSatisfy { $0.facts.player == .white })
        for item in items {
            for lang in NotationLanguage.allCases {
                let text = Templates.explain(item.facts, lang)
                let errs = GroundingValidator.validate(text, facts: item.facts, language: lang)
                #expect(errs.isEmpty, "\(lang) template for ply \(item.ply): \(text) → \(errs)")
                if !errs.isEmpty { print("TEMPLATE-FAIL \(lang): \(text) → \(errs)") }
            }
        }
        print("REVIEW: " + ranked.map { "\($0.ply / 2 + 1). \($0.facts.played.san) \($0.facts.severity) (drop \(String(format: "%.2f", $0.drop)))" }.joined(separator: "; "))
    }
}

@Suite("Position coach")
struct PositionCoachTests {
    func position() throws -> GameState {
        var g = try GameState()
        for s in ["e4", "e5", "Nf3", "Nc6", "Bc4", "Nd4", "Nxe5", "Qg5"] { try g.play(san: s) }
        return g
    }

    @Test func recapTemplatesAreGrounded() async throws {
        let f = PositionFacts.build(game: try position(), player: .white, bestMove: "e5f7", note: "attack f7")
        #expect(f.dangers.contains { $0.kind == .hanging })
        for lang in NotationLanguage.allCases {
            let e = await CoachService(transport: nil).recap(f, language: lang)
            #expect(GroundingValidator.validate(e.text, facts: f, language: lang).isEmpty, "\(e.text)")
            let a = await CoachService(transport: nil).answer("What should I do?", facts: f, language: lang)
            #expect(GroundingValidator.validate(a.text, facts: f, language: lang).isEmpty, "\(a.text)")
        }
        let hu = PositionTemplates.recap(f, .hungarian)
        #expect(hu.hasPrefix("Világossal játszol. Az utolsó lépések: Hd4, Hxe5, Vg5."))
    }

    @Test func groundedLLMRecapIsUsed() async throws {
        let f = PositionFacts.build(game: try position(), player: .white, bestMove: "e5f7", note: nil)
        let good = "You are playing white and it is your move. Your opponent's queen on g5 attacks your knight on e5, so look after it."
        let e = await CoachService(transport: RecordedTransport(answers: [good])).recap(f, language: .english)
        #expect(e.source == .llm)
    }
}

@Suite("Recorded LM Studio answers", .enabled(if: hasStockfish))
struct RecordedLLMTests {
    @Test func recordedAnswersStillPassTheValidator() async throws {
        let url = try #require(Bundle.module.url(forResource: "recorded-llm", withExtension: "json", subdirectory: "Fixtures"))
        let records = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: String]])
        #expect(records.count >= 2)
        let sf = StockfishEngine(executable: stockfishPath, threads: 1) // one thread: deterministic search
        let items = try await Review.run(try fixtureGame(), player: .white, engine: sf, depth: 12)
        await sf.shutdown()
        for r in records {
            let item = try #require(items.first { "\($0.ply)" == r["ply"] })
            let lang: NotationLanguage = r["lang"] == "hu" ? .hungarian : .english
            let e = await CoachService(transport: RecordedTransport(answers: [r["text"]!])).explain(item.facts, language: lang)
            #expect(e.source == .llm, "recorded answer rejected: \(r["text"]!)")
        }
    }
}
