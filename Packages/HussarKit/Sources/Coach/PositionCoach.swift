import Foundation
import ChessCore

extension CoachService {
    /// "Where was I?": 2–3 sentences about the position (the owner's note is shown verbatim by the UI).
    public func recap(_ facts: PositionFacts, language: NotationLanguage) async -> Explanation {
        await grounded(facts, language, system: PositionPrompt.recapSystem(language), user: PositionPrompt.user(facts, language, question: nil),
                       template: PositionTemplates.recap(facts, language))
    }

    /// An answer to the owner's question about the current position (Learn games only).
    public func answer(_ question: String, facts: PositionFacts, language: NotationLanguage) async -> Explanation {
        await grounded(facts, language, system: PositionPrompt.answerSystem(language), user: PositionPrompt.user(facts, language, question: question),
                       template: PositionTemplates.answer(facts, language))
    }

    func grounded(_ facts: some GroundingFacts, _ lang: NotationLanguage, system: String, user: String, template: String) async -> Explanation {
        guard let transport else { return Explanation(text: template, source: .template, rejected: []) }
        var rejected: [[String]] = []
        for _ in 0..<2 {
            guard let text = try? await transport.complete(system: system, user: user) else { break }
            let errs = GroundingValidator.validate(text, facts: facts, language: lang)
            if errs.isEmpty { return Explanation(text: text, source: .llm, rejected: rejected) }
            rejected.append(errs)
        }
        return Explanation(text: template, source: .template, rejected: rejected)
    }
}

enum PositionTemplates {
    static func materialEN(_ n: Int) -> String {
        let a = abs(n)
        let amount = a == 1 ? "a pawn" : a == 2 ? "two pawns" : a <= 4 ? "about a piece" : a <= 7 ? "about a rook" : "a lot of material"
        return n == 0 ? "Material is level." : n > 0 ? "You are \(amount) ahead." : "You are \(amount) behind."
    }

    static func materialHU(_ n: Int) -> String {
        let a = abs(n)
        let amount = a == 1 ? "egy gyaloggal" : a == 2 ? "két gyaloggal" : a <= 4 ? "nagyjából egy könnyűtiszttel" : a <= 7 ? "nagyjából egy bástyával" : "sok anyaggal"
        return n == 0 ? "Az anyag egyenlő." : n > 0 ? "\(Templates.cap(amount)) többed van." : "\(Templates.cap(amount)) kevesebb anyagod van."
    }

    static func danger(_ f: PositionFacts, _ lang: NotationLanguage) -> String? {
        if let t = f.dangers.first(where: { $0.kind == .mateThreat }), let san = t.san {
            return lang == .english ? "Careful: your opponent threatens mate with \(san)."
                : "Vigyázz: az ellenfeled mattal fenyeget (\(SANLocalizer.display(san, in: .hungarian)))."
        }
        if let h = f.dangers.first(where: { $0.kind == .hanging }), let sq = h.squares.first, let p = h.pieces.first {
            return lang == .english ? "Careful: your \(p.rawValue) on \(sq) is under attack."
                : "Vigyázz: \(Templates.art(sq.name)) \(Templates.adj(sq)) \(Templates.huYourNom[p]!) támadás alatt áll."
        }
        return nil
    }

    static func recap(_ f: PositionFacts, _ lang: NotationLanguage) -> String {
        var parts: [String] = []
        if lang == .english {
            parts.append("You are playing \(f.player.rawValue).")
            if !f.lastMoves.isEmpty { parts.append("The last moves were \(f.lastMoves.map(\.san).joined(separator: ", ")).") }
            parts.append(materialEN(f.materialBalance))
            if let d = danger(f, .english) { parts.append(d) }
            parts.append(f.playerToMove ? "It is your move." : "It is your opponent's move.")
        } else {
            parts.append(f.player == .white ? "Világossal játszol." : "Sötéttel játszol.")
            if !f.lastMoves.isEmpty { parts.append("Az utolsó lépések: \(f.lastMoves.map { SANLocalizer.display($0.san, in: .hungarian) }.joined(separator: ", ")).") }
            parts.append(materialHU(f.materialBalance))
            if let d = danger(f, .hungarian) { parts.append(d) }
            parts.append(f.playerToMove ? "Te következel." : "Az ellenfeled következik.")
        }
        return parts.joined(separator: " ")
    }

    static func answer(_ f: PositionFacts, _ lang: NotationLanguage) -> String {
        var parts: [String] = []
        if let d = danger(f, lang) { parts.append(d) }
        if let b = f.best {
            parts.append(lang == .english ? "A good move here is \(b.san)."
                         : "\(Templates.cap(Templates.art(SANLocalizer.display(b.san, in: .hungarian)))) \(SANLocalizer.display(b.san, in: .hungarian)) jó lépés lenne itt.")
        }
        parts.append(lang == .english ? materialEN(f.materialBalance) : materialHU(f.materialBalance))
        if parts.count < 2 {
            parts.insert(lang == .english ? "I can only talk about the facts of this position." : "Csak ennek az állásnak a tényeiről tudok beszélni.", at: 0)
        }
        return parts.joined(separator: " ")
    }
}

enum PositionPrompt {
    static func recapSystem(_ lang: NotationLanguage) -> String {
        lang == .english
            ? "You are a warm chess coach. The player comes back to a game after a break. Using ONLY the FACTS, write 2-3 short sentences that remind them where the game stands: their colour, the last moves, material and any danger. No numbers, no lists, never invent moves or squares. Say 'your knight' for the player's pieces and 'your opponent's knight' for the others."
            : "Kedves sakkedző vagy. A játékos szünet után tér vissza a játszmájához. KIZÁRÓLAG a TÉNYEK alapján írj 2-3 rövid, természetes magyar mondatot tegezve: milyen színnel játszik, mik voltak az utolsó lépések, mi az anyagi helyzet, és van-e veszély. Ne írj számokat, ne találj ki lépést vagy mezőt. Szóhasználat: világos/sötét; a játékos bábui 'a huszárod', az ellenféléi 'az ellenfél huszárja'."
    }

    static func answerSystem(_ lang: NotationLanguage) -> String {
        lang == .english
            ? "You are a warm, patient chess coach for a beginner. Answer the player's QUESTION in 2-3 short sentences using ONLY the FACTS about the current position. If the facts do not answer it, say so kindly. No numbers, never invent moves, squares or threats."
            : "Kedves, türelmes sakkedző vagy egy kezdő mellett. Válaszolj a játékos KÉRDÉSÉRE 2-3 rövid magyar mondatban, tegezve, KIZÁRÓLAG a jelenlegi állás TÉNYEI alapján. Ha a tények nem adnak választ, mondd meg kedvesen. Ne írj számokat, ne találj ki lépést, mezőt vagy fenyegetést. Szóhasználat: világos/sötét."
    }

    static func user(_ f: PositionFacts, _ lang: NotationLanguage, question: String?) -> String {
        func move(_ m: MoveFact) -> [String: Any] {
            ["san": SANLocalizer.display(m.san, in: lang), "by": PieceNames.colour(m.color, lang), "piece": PieceNames.name(m.piece, lang), "from": m.from.name, "to": m.to.name]
        }
        var d: [String: Any] = [
            "you_play": PieceNames.colour(f.player, lang),
            "your_move_now": f.playerToMove,
            "last_moves": f.lastMoves.map(move),
            "material": lang == .english ? PositionTemplates.materialEN(f.materialBalance) : PositionTemplates.materialHU(f.materialBalance),
        ]
        if let b = f.best { d["good_move_for_you"] = move(b) }
        if !f.dangers.isEmpty {
            d["dangers_for_you"] = f.dangers.map { m in
                ["type": m.kind.rawValue, "pieces": zip(m.pieces, m.squares).map { "\(PieceNames.name($0.0, lang)) \($0.1.name)" },
                 "move": m.san.map { SANLocalizer.display($0, in: lang) } ?? ""] as [String: Any]
            }
        }
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]), as: UTF8.self)
        let head = lang == .english ? "FACTS: " : "TÉNYEK: "
        guard let q = question else { return head + json }
        return head + json + (lang == .english ? "\nQUESTION: " : "\nKÉRDÉS: ") + q
    }
}
