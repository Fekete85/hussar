import Foundation
import ChessCore

/// Where chat completions go. Tests use recorded responses; the app uses LM Studio over HTTP.
public protocol LLMTransport: Sendable {
    func complete(system: String, user: String) async throws -> String
}

public struct LLMSettings: Codable, Sendable, Equatable {
    public var enabled = true
    public var endpoint = URL(string: "http://localhost:1234/v1")!
    public var model = "qwen/qwen3.8-27b"
    /// LM Studio unloads the model after this many idle seconds (so it frees memory while the owner works).
    public var ttlSeconds = 600
    public init() {}
}

/// LM Studio's OpenAI-compatible API (`/v1/chat/completions`), reasoning off, with an idle TTL.
public struct LMStudioTransport: LLMTransport {
    public let settings: LLMSettings
    public let session: URLSession
    public init(settings: LLMSettings, session: URLSession = .shared) { self.settings = settings; self.session = session }

    public func complete(system: String, user: String) async throws -> String {
        var req = URLRequest(url: settings.endpoint.appending(path: "chat/completions"))
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": settings.model, "temperature": 0.3, "max_tokens": 400, "ttl": settings.ttlSeconds,
            "reasoning_effort": "none",
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = (json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
              let content = msg["content"] as? String else { throw CoachError.badResponse }
        return content.replacingOccurrences(of: "<think>[\\s\\S]*?</think>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Is LM Studio reachable and serving the model? (onboarding / settings check)
    public func check() async -> Bool {
        var req = URLRequest(url: settings.endpoint.appending(path: "models")); req.timeoutInterval = 3
        guard let (data, resp) = try? await session.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["data"] as? [[String: Any]] else { return false }
        return models.contains { ($0["id"] as? String) == settings.model }
    }
}

public enum CoachError: Error { case badResponse, disabled }

/// One explanation and where it came from.
public struct Explanation: Sendable, Equatable {
    public enum Source: String, Sendable { case llm, template }
    public let text: String
    public let source: Source
    /// Validator findings of rejected LLM attempts (empty when the first try passed).
    public let rejected: [[String]]
    public init(text: String, source: Source, rejected: [[String]]) { self.text = text; self.source = source; self.rejected = rejected }
}

/// Turns facts into friendly text: the LLM when available and grounded, otherwise templates.
public struct CoachService: Sendable {
    public let transport: LLMTransport?

    public init(transport: LLMTransport?) { self.transport = transport }

    public func explain(_ facts: FactSet, language: NotationLanguage) async -> Explanation {
        guard let transport else { return Explanation(text: Templates.explain(facts, language), source: .template, rejected: []) }
        var rejected: [[String]] = []
        for _ in 0..<2 { // first try + one retry (ADR-0003)
            guard let text = try? await transport.complete(system: Prompt.system(language), user: Prompt.user(facts, language)) else { break }
            let errs = GroundingValidator.validate(text, facts: facts, language: language)
            if errs.isEmpty { return Explanation(text: text, source: .llm, rejected: rejected) }
            rejected.append(errs)
        }
        return Explanation(text: Templates.explain(facts, language), source: .template, rejected: rejected)
    }
}

/// The prompt: semantic, localized facts – never raw engine scores.
public enum Prompt {
    public static func system(_ lang: NotationLanguage) -> String {
        switch lang {
        case .english:
            "You are a warm, patient chess coach for a beginner. You get FACTS computed by a chess engine. "
            + "Write 2-3 short sentences in plain English: why the played move was a mistake, and what the better move does. "
            + "Use ONLY the moves, squares and pieces named in the FACTS, and only in the roles the FACTS give them. "
            + "The player (you) plays the you_play colour; say 'your knight' for the player's pieces and 'your opponent's knight' for the others. "
            + "Do not use numbers or engine scores. Never invent moves, threats or plans. No headings, no lists."
        case .hungarian:
            "Kedves, türelmes sakkedző vagy egy kezdő mellett. Egy sakkmotor által kiszámolt TÉNYEKET kapsz. "
            + "Írj 2-3 rövid, természetes magyar mondatot tegező formában: miért volt hiba a megtett lépés, és mit ér el a jobb lépés. "
            + "KIZÁRÓLAG a TÉNYEK-ben megnevezett lépéseket, mezőket és bábukat használd, és csak abban a szerepben, ahogy ott szerepelnek. "
            + "Ne írj számokat vagy motor-értékelést. Ne találj ki lépést, fenyegetést vagy tervet. "
            + "Szóhasználat: világos és sötét (nem fehér és fekete); király, vezér, bástya, futó, huszár, gyalog; "
            + "a lépéseket pontosan úgy írd, ahogy a TÉNYEK-ben vannak. Nincs címsor, nincs felsorolás. "
            + "A játékos (te) a you_play színnel játszik; az ellenfél a másik szín. A játékos bábuit 'a huszárod', az ellenfélét 'az ellenfél huszárja' formában írd. "
            + "Ügyelj a helyesírásra és a természetes magyar mondatokra. Stílusminta: "
            + "„A Hg5 után a d5-ös futód védtelen maradt, és az ellenfél vezére ingyen leüthette. Jobb lett volna a Fe4, amivel a futó biztonságba kerül.”"
        }
    }

    public static func user(_ f: FactSet, _ lang: NotationLanguage) -> String {
        func piece(_ k: PieceKind) -> String { PieceNames.name(k, lang) }
        func colour(_ c: PieceColor) -> String { PieceNames.colour(c, lang) }
        func move(_ m: MoveFact) -> [String: Any] {
            var d: [String: Any] = ["san": SANLocalizer.display(m.san, in: lang), "piece": piece(m.piece), "from": m.from.name, "to": m.to.name]
            if let c = m.captured, let s = m.capturedSquare { d["captures"] = ["piece": piece(c), "square": s.name] }
            if m.givesCheck { d["gives_check"] = true }
            if m.isMate { d["checkmate"] = true }
            return d
        }
        func motif(_ m: Motif) -> [String: Any] {
            var d: [String: Any] = ["type": m.kind.rawValue, "side": colour(m.side),
                                    "pieces": zip(m.pieces, m.squares).map { "\(piece($0.0)) \($0.1.name)" }]
            if let san = m.san { d["move"] = SANLocalizer.display(san, in: lang) }
            return d
        }
        var facts: [String: Any] = [
            "you_play": colour(f.player),
            "severity": lang == .english ? f.severity.rawValue : Templates.huSeverity[f.severity]!,
            "played_move": move(f.played),
            "better_move": move(f.best),
        ]
        if let r = f.reply { facts["opponent_best_reply"] = move(r) }
        if !f.bestMotifs.isEmpty { facts["better_move_ideas"] = f.bestMotifs.map(motif) }
        if !f.playedMotifs.isEmpty { facts["problems_after_played_move"] = f.playedMotifs.map(motif) }
        if !f.replyMotifs.isEmpty { facts["opponent_ideas_after_reply"] = f.replyMotifs.map(motif) }
        let data = try! JSONSerialization.data(withJSONObject: facts, options: [.sortedKeys])
        return (lang == .english ? "FACTS: " : "TÉNYEK: ") + String(decoding: data, as: UTF8.self)
    }
}
