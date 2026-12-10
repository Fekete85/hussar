import Foundation
import Testing
@testable import Coach
import ChessCore
import Engine

/// The facts for one recorded explanation, rebuilt from the fixture position with Stockfish.
enum ExplainKind: String, CaseIterable { case whyBest, whyWeaker, whyTheirs, plan }

func explainFacts(_ c: CoachPosition, _ kind: ExplainKind, engine sf: StockfishEngine) async throws -> (any GroundingFacts, WhyFacts?, PlanFacts?)? {
    let g = try GameState(fen: c.fen)
    let a = try await sf.analyse(g, depth: 12)
    guard let best = a.best?.pv, let first = best.first else { return nil }
    switch kind {
    case .plan:
        guard let p = PlanFacts.build(game: g, pv: best) else { return nil }
        return (p, nil, p)
    case .whyTheirs:
        guard let f = WhyFacts.theirs(before: g, played: first, player: g.sideToMove.opposite) else { return nil }
        return (f, f, nil)
    case .whyBest:
        var after = g; try after.play(uci: first)
        let reply = try await sf.analyse(after, depth: 12).best?.pv ?? []
        guard let f = WhyFacts.mine(before: g, played: first, bestLine: best, replyLine: reply, drop: 0) else { return nil }
        return (f, f, nil)
    case .whyWeaker:
        guard let w = c.weaker else { return nil }
        var wa = g; try wa.play(uci: w)
        let b = try await sf.analyse(wa, depth: 12)
        let drop = (a.best?.expectedScore ?? 0.5) - (1 - (b.best?.expectedScore ?? 0.5))
        guard let f = WhyFacts.mine(before: g, played: w, bestLine: best, replyLine: b.best?.pv ?? [], drop: drop) else { return nil }
        return (f, f, nil)
    }
}

/// E5 evidence against the real LM Studio. Not part of the normal suite:
///   HUSSAR_LIVE_LLM=1 swift test --filter LiveExplain
/// Writes the accepted answers to Fixtures/recorded-explain.json (replayed by RecordedExplainTests).
@Suite("Live explanations (LM Studio)", .enabled(if: ProcessInfo.processInfo.environment["HUSSAR_LIVE_LLM"] == "1" && hasStockfish))
struct LiveExplainTests {
    @Test func whyAndPlanInEnglishAndHungarian() async throws {
        let sf = StockfishEngine(executable: stockfishPath, threads: 1)
        let transport = LMStudioTransport(settings: LLMSettings())
        #expect(await transport.check(), "LM Studio is not serving \(LLMSettings().model)")
        let coach = CoachService(transport: transport)
        var recorded: [[String: String]] = []
        var llm = 0, template = 0, total = 0
        let picks = coachPositions.filter { ["Italian", "Ruy Lopez, Black", "Scholar's threat", "Fried Liver danger", "defend e4", "knight fork", "hanging bishop", "Queen's Gambit Declined"].contains($0.name) }
        for c in picks {
            for kind in ExplainKind.allCases {
                guard let (facts, why, plan) = try await explainFacts(c, kind, engine: sf) else { continue }
                for lang in NotationLanguage.allCases {
                    let start = Date()
                    let e = why != nil ? await coach.why(why!, language: lang) : await coach.plan(plan!, language: lang)
                    let errs = GroundingValidator.validate(e.text, facts: facts, language: lang)
                    #expect(errs.isEmpty)
                    total += 1
                    if e.source == .llm {
                        llm += 1
                        let data = try why != nil ? JSONEncoder().encode(why!) : JSONEncoder().encode(plan!)
                        recorded.append(["position": c.name, "kind": kind.rawValue, "lang": lang.rawValue, "text": e.text, "facts": String(decoding: data, as: UTF8.self)])
                    } else { template += 1 }
                    print("LIVE \(lang.rawValue) \(c.name) \(kind.rawValue) [\(e.source.rawValue), rejected \(e.rejected.count) \(e.rejected), \(String(format: "%.1f", Date().timeIntervalSince(start))) s, validator \(errs.isEmpty ? "PASS" : "FAIL \(errs)")]: \(e.text)")
                }
            }
        }
        await sf.shutdown()
        print("LIVE SUMMARY: \(total) explanations (EN+HU) → \(llm) LLM, \(template) template fallback, all validator PASS")
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/recorded-explain.json")
        try JSONSerialization.data(withJSONObject: recorded, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }
}

/// Replays the recorded LM Studio answers through the validator, with the facts they were made
/// from (stored with them: Stockfish lines vary between runs). No LLM or engine needed.
@Suite("Recorded explanations")
struct RecordedExplainTests {
    @Test func recordedAnswersStillPassTheValidator() throws {
        let url = try #require(Bundle.module.url(forResource: "recorded-explain", withExtension: "json", subdirectory: "Fixtures"))
        let items = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: String]])
        #expect(items.count >= 20)
        for item in items {
            let lang = try #require(NotationLanguage(rawValue: item["lang"]!))
            let data = Data(item["facts"]!.utf8)
            let facts: any GroundingFacts = item["kind"] == "plan" ? try JSONDecoder().decode(PlanFacts.self, from: data) : try JSONDecoder().decode(WhyFacts.self, from: data)
            let errs = GroundingValidator.validate(item["text"]!, facts: facts, language: lang)
            #expect(errs == [], "\(errs) \(item["text"]!)")
        }
    }
}
