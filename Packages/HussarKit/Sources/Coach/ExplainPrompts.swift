import Foundation
import ChessCore

extension CoachService {
    /// "Why my move?" / "Why that move?": LLM wording of the facts, validated; template fallback.
    public func why(_ facts: WhyFacts, language: NotationLanguage) async -> Explanation {
        await grounded(facts, language, system: ExplainPrompt.whySystem(facts.subject, language),
                       user: ExplainPrompt.user(facts, language), template: PurposeTemplates.why(facts, language))
    }

    /// The plan of the hint card and the Plan button.
    public func plan(_ facts: PlanFacts, language: NotationLanguage) async -> Explanation {
        await grounded(facts, language, system: ExplainPrompt.planSystem(language),
                       user: ExplainPrompt.user(facts, language), template: PurposeTemplates.plan(facts, language))
    }
}

/// Prompts for the 1.1 explanations: the facts go in as localized phrases built by code.
enum ExplainPrompt {
    static let enRules = "Use ONLY the moves, squares and pieces named in the FACTS, in the roles the FACTS give them. Say 'your knight' for the player's pieces and 'your opponent's knight' for the others. No numbers or engine scores, never invent moves, threats or plans. Do not add reasons, ideas or judgements of your own (such as pressure, kingside, solid, weak): only reword what_it_does. No headings, no lists."
    static let huRules = "KIZÁRÓLAG a TÉNYEK-ben megnevezett lépéseket, mezőket és bábukat használd, abban a szerepben, ahogy ott szerepelnek. A játékos bábui 'a huszárod', az ellenféléi 'az ellenfél huszárja'. Ne írj számokat vagy motor-értékelést, ne találj ki lépést, fenyegetést vagy tervet. Szóhasználat: világos/sötét (nem fehér/fekete); a lépéseket pontosan úgy írd, ahogy a TÉNYEK-ben vannak. Ne tegyél hozzá saját indoklást, ötletet vagy értékelést (pl. nyomás, királyszárny, megszilárdít, gyenge): csak a what_it_does tartalmát fogalmazd meg. Nincs címsor, nincs felsorolás. Természetes, helyes magyar mondatok, tegezve; a névelő mássalhangzóval ejtett szó előtt 'a' (a h3, a d3), magánhangzóval ejtett előtt 'az' (az e4, az f3, az Fb5)."

    static func whySystem(_ s: WhyFacts.Subject, _ lang: NotationLanguage) -> String {
        switch (s, lang) {
        case (.mine, .english):
            "You are a warm, patient chess coach for a beginner. The player asks why their last move was good or bad. In 2-3 short sentences explain its PURPOSE (what it does), never just that it was the best move. If the FACTS give a refutation, say what the opponent's answer does and what the better move does; if they give a worse natural alternative, say why it would be worse. " + enRules
        case (.mine, .hungarian):
            "Kedves, türelmes sakkedző vagy egy kezdő mellett. A játékos azt kérdezi, miért volt jó vagy rossz az utolsó lépése. 2-3 rövid mondatban magyarázd el a lépés CÉLJÁT (mit csinál), soha ne csak annyit, hogy ez volt a legjobb lépés. Ha a TÉNYEK cáfolatot adnak, mondd el, mit csinál az ellenfél válasza és mit a jobb lépés; ha egy rosszabb, természetes alternatívát adnak, mondd el, miért lett volna rosszabb. " + huRules
        case (.theirs, .english):
            "You are a warm, patient chess coach for a beginner. The player asks why their opponent played the last move. In 2 short sentences say what that move does or aims at, from the player's point of view. Do not suggest a move for the player. " + enRules
        case (.theirs, .hungarian):
            "Kedves, türelmes sakkedző vagy egy kezdő mellett. A játékos azt kérdezi, miért lépte az ellenfele az utolsó lépést. 2 rövid mondatban mondd el, mit csinál vagy mire céloz ez a lépés a játékos szemszögéből. Ne javasolj lépést a játékosnak. " + huRules
        }
    }

    static func planSystem(_ lang: NotationLanguage) -> String {
        lang == .english
            ? "You are a warm, patient chess coach for a beginner. Describe the likely PLAN of the next moves in 2-3 short sentences, in the order of the steps in the FACTS, with what each step does. Call it a likely plan. " + enRules
            : "Kedves, türelmes sakkedző vagy egy kezdő mellett. 2-3 rövid mondatban írd le a következő lépések valószínű TERVÉT, a TÉNYEK-ben megadott sorrendben, és hogy melyik lépés mit csinál. Nevezd valószínű tervnek. " + huRules
    }

    static func move(_ p: MovePurpose, player: PieceColor, _ lang: NotationLanguage) -> [String: Any] {
        ["move": SANLocalizer.display(p.move.san, in: lang),
         "by": p.move.color == player ? (lang == .english ? "you" : "te") : (lang == .english ? "your opponent" : "az ellenfeled"),
         "what_it_does": p.aims.prefix(3).map { PurposeTemplates.phrase($0, move: p.move, player: player, lang) }]
    }

    static func json(_ d: [String: Any], _ lang: NotationLanguage) -> String {
        (lang == .english ? "FACTS: " : "TÉNYEK: ") + String(decoding: try! JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]), as: UTF8.self)
    }

    static func user(_ f: WhyFacts, _ lang: NotationLanguage) -> String {
        var d: [String: Any] = ["you_play": PieceNames.colour(f.player, lang), "the_move": move(f.purpose, player: f.player, lang)]
        if let s = f.severity { d["verdict"] = lang == .english ? s.rawValue : Templates.huSeverity[s]! }
        if let r = f.reply { d["opponent_answer"] = move(r, player: f.player, lang) }
        if let b = f.better { d["better_move"] = move(b, player: f.player, lang) }
        if let n = f.natural, let s = f.naturalSeverity {
            var alt = move(n, player: f.player, lang)
            alt["verdict"] = lang == .english ? s.rawValue : Templates.huSeverity[s]!
            if let r = f.naturalReply { alt["opponent_answer"] = move(r, player: f.player, lang) }
            d["natural_alternative_that_is_worse"] = alt
        }
        return json(d, lang)
    }

    static func user(_ f: PlanFacts, _ lang: NotationLanguage) -> String {
        json(["you_play": PieceNames.colour(f.player, lang),
              "steps_in_order": f.steps.prefix(3).map { move($0, player: f.player, lang) }], lang)
    }
}
