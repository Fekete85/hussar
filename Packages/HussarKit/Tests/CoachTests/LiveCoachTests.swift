import Foundation
import Testing
@testable import Coach
import ChessCore
import Engine

/// D6 evidence against the real LM Studio. Not part of the normal suite:
///   HUSSAR_LIVE_LLM=1 swift test --filter LiveCoach
/// Writes the accepted answers to Fixtures/recorded-llm.json (replayed by RecordedLLMTests).
@Suite("Live coach (LM Studio)", .enabled(if: ProcessInfo.processInfo.environment["HUSSAR_LIVE_LLM"] == "1" && hasStockfish))
struct LiveCoachTests {
    @Test func reviewOfTheFixtureGameInEnglishAndHungarian() async throws {
        let sf = StockfishEngine(executable: stockfishPath, threads: 1) // one thread: deterministic search
        let items = Review.ranked(try await Review.run(try fixtureGame(), player: .white, engine: sf, depth: 12))
        await sf.shutdown()
        let transport = LMStudioTransport(settings: LLMSettings())
        #expect(await transport.check(), "LM Studio is not serving \(LLMSettings().model)")
        var recorded: [[String: String]] = []
        var llm = 0, template = 0
        for item in items {
            for lang in NotationLanguage.allCases {
                let start = Date()
                let e = await CoachService(transport: transport).explain(item.facts, language: lang)
                let errs = GroundingValidator.validate(e.text, facts: item.facts, language: lang)
                #expect(errs.isEmpty)
                if e.source == .llm { llm += 1 } else { template += 1 }
                print("LIVE \(lang.rawValue) \(item.facts.played.san) [\(e.source.rawValue), rejected \(e.rejected.count), \(String(format: "%.1f", Date().timeIntervalSince(start))) s, validator \(errs.isEmpty ? "PASS" : "FAIL \(errs)")]: \(e.text)")
                if e.source == .llm { recorded.append(["ply": "\(item.ply)", "lang": lang.rawValue, "text": e.text]) }
            }
        }
        print("LIVE SUMMARY: \(items.count) mistakes × 2 languages → \(llm) LLM, \(template) template fallback, all validator PASS")
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/recorded-llm.json")
        try JSONSerialization.data(withJSONObject: recorded, options: [.prettyPrinted, .sortedKeys]).write(to: url)

        // LM Studio stopped / unreachable: the same items still get valid explanations
        var off = LLMSettings(); off.endpoint = URL(string: "http://127.0.0.1:9/v1")!
        for item in items {
            for lang in NotationLanguage.allCases {
                let e = await CoachService(transport: LMStudioTransport(settings: off)).explain(item.facts, language: lang)
                #expect(e.source == .template)
                #expect(GroundingValidator.validate(e.text, facts: item.facts, language: lang).isEmpty)
                print("FALLBACK \(lang.rawValue) \(item.facts.played.san) [template, validator PASS]: \(e.text)")
            }
        }
    }
}
