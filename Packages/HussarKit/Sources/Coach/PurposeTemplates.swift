import Foundation
import ChessCore

/// Template wording of `MovePurpose` aims, plans and "Why?" answers (EN/HU). Built only from the
/// facts, and checked by the grounding validator in the tests.
public enum PurposeTemplates {
    // MARK: Aims as verb phrases ("develops your knight" / "fejleszti a huszárodat")

    /// `mover`: who plays the move; `player`: the owner (decides "your" / "your opponent's").
    public static func phrase(_ a: Aim, move m: MoveFact, player: PieceColor, _ lang: NotationLanguage) -> String {
        lang == .english ? en(a, m, player) : hu(a, m, player)
    }

    /// Up to two aims joined: "develops your knight and fights for the centre (d4, e5)".
    public static func phrases(_ p: MovePurpose, player: PieceColor, _ lang: NotationLanguage, max: Int = 2) -> String {
        var picked: [Aim] = []
        for a in p.aims where picked.count < max {
            if case .check = a, picked.contains(where: { if case .mate = $0 { true } else { false } }) { continue }
            picked.append(a)
        }
        if picked.isEmpty { picked = [p.headline] }
        let parts = picked.map { phrase($0, move: p.move, player: player, lang) }
        return parts.joined(separator: lang == .english ? " and " : ", és ")
    }

    static func whoseEN(_ c: PieceColor, _ player: PieceColor, mover: Bool) -> String {
        c == player ? "your" : (mover ? "their" : "your opponent's")
    }

    static func en(_ a: Aim, _ m: MoveFact, _ player: PieceColor) -> String {
        let mine = whoseEN(m.color, player, mover: true), theirs = whoseEN(m.color.opposite, player, mover: false)
        switch a {
        case .mate: return "gives checkmate"
        case .check: return "gives check"
        case .escapeCheck: return "gets out of check"
        case .capture(let k, let s, let trade):
            return trade ? "trades by taking \(theirs) \(k.rawValue) on \(s)" : "takes \(theirs) \(k.rawValue) on \(s)"
        case .promote(let k): return "turns the pawn into a \(k.rawValue)"
        case .threatenMate(let san, _, _, _): return "threatens mate with \(san)"
        case .fork(let ks, let ss):
            let t = zip(ks, ss).map { "\($0.0.rawValue) on \($0.1)" }
            return "attacks \(theirs) \(t.joined(separator: " and ")) at once"
        case .pin(let k, let s, let bk, let bs): return "pins \(theirs) \(k.rawValue) on \(s) to the \(bk.rawValue) on \(bs)"
        case .skewer(let k, let s, let bk, let bs): return "skewers \(theirs) \(k.rawValue) on \(s) and the \(bk.rawValue) on \(bs) behind it"
        case .discovered(let bk, let bs, let tk, let ts): return "opens a line for \(mine) \(bk.rawValue) on \(bs) to attack \(theirs) \(tk.rawValue) on \(ts)"
        case .attack(let k, let s): return "attacks \(theirs) \(k.rawValue) on \(s)"
        case .stopMate(let san, _, _, _): return "stops the mate threat \(san)"
        case .rescue(let k): return "brings \(mine) \(k.rawValue) to safety"
        case .defend(let k, let s): return "protects \(mine) \(k.rawValue) on \(s)"
        case .castle: return "castles, so \(mine) king is safer"
        case .develop(let k): return "develops \(mine) \(k.rawValue)"
        case .openFile(let k, let open): return "puts \(mine) \(k.rawValue) on \(open ? "an open" : "a half-open") file"
        case .passedPawn(let s): return "creates a passed pawn on \(s)"
        case .centre(let ss): return ss.count == 1 ? "fights for the centre square \(ss[0])" : "fights for the centre squares \(ss.map(\.name).joined(separator: " and "))"
        case .prepares(let n): return "prepares \(n.san)"
        case .safe: return "keeps all \(mine) pieces protected"
        case .moves(let k, let s): return "brings \(mine) \(k.rawValue) to \(s)"
        }
    }

    // Hungarian possessives: the player's pieces "a c6-os huszárod", the opponent's "az ellenfél c6-os huszárja".
    static let huTheirNom: [PieceKind: String] = [.king: "királya", .queen: "vezére", .rook: "bástyája", .bishop: "futója", .knight: "huszárja", .pawn: "gyalogja"]
    static let huPromote: [PieceKind: String] = [.queen: "vezérré", .rook: "bástyává", .bishop: "futóvá", .knight: "huszárrá"]

    /// Accusative noun phrase: "a c6-os huszárodat" / "az ellenfél c6-os huszárját" (square optional).
    /// `own`: the mover's own piece while the mover is the opponent ("a saját huszárját").
    static func huAcc(_ k: PieceKind, _ s: Sq?, owner: PieceColor, player: PieceColor, own: Bool = false) -> String {
        let sq = s.map { Templates.adj($0) + " " } ?? ""
        if own && owner != player { return "a saját " + sq + Templates.huTheirAcc[k]! }
        if owner == player {
            let w = sq + Templates.huYourAcc[k]!
            return (s == nil ? artWord(w) : Templates.art(w)) + " " + w
        }
        return "az ellenfél " + sq + Templates.huTheirAcc[k]!
    }

    static func huNom(_ k: PieceKind, _ s: Sq?, owner: PieceColor, player: PieceColor) -> String {
        let sq = s.map { Templates.adj($0) + " " } ?? ""
        if owner == player {
            let w = sq + Templates.huYourNom[k]!
            return (s == nil ? artWord(w) : Templates.art(w)) + " " + w
        }
        return "az ellenfél " + sq + huTheirNom[k]!
    }

    /// "a" / "az" before an ordinary word (only vowels take "az").
    static func artWord(_ w: String) -> String { "aáeéiíoóöőuúüű".contains(w.first ?? "x") ? "az" : "a" }

    static func hd(_ san: String) -> String { SANLocalizer.display(san, in: .hungarian) }

    static func hu(_ a: Aim, _ m: MoveFact, _ player: PieceColor) -> String {
        let me = m.color, them = m.color.opposite
        switch a {
        case .mate: return "mattot ad"
        case .check: return "sakkot ad"
        case .escapeCheck: return "kivédi a sakkot"
        case .capture(let k, let s, let trade):
            return "leüti \(huAcc(k, s, owner: them, player: player))" + (trade ? ", ez csere" : "")
        case .promote(let k): return "\(huPromote[k] ?? "vezérré") változtatja a gyalogot"
        case .threatenMate(let san, _, _, _): return "mattal fenyeget (\(hd(san)))"
        case .fork(let ks, let ss):
            let t = zip(ks, ss).map { huAcc($0.0, $0.1, owner: them, player: player) }
            return "egyszerre támadja \(t.joined(separator: " és "))"
        case .pin(let k, let s, let bk, let bs):
            return "leköti \(huAcc(k, s, owner: them, player: player)), mert mögötte áll \(huNom(bk, bs, owner: them, player: player))"
        case .skewer(let k, let s, let bk, let bs):
            return "támadja \(huAcc(k, s, owner: them, player: player)), és mögötte \(huAcc(bk, bs, owner: them, player: player)) is (nyárs)"
        case .discovered(let bk, let bs, let tk, let ts):
            return "szabaddá tesz egy vonalat, így \(huNom(bk, bs, owner: me, player: player)) támadja \(huAcc(tk, ts, owner: them, player: player))"
        case .attack(let k, let s): return "támadja \(huAcc(k, s, owner: them, player: player))"
        case .stopMate(let san, _, _, _): return "kivédi a mattfenyegetést (\(hd(san)))"
        case .rescue(let k): return "biztonságba viszi \(huAcc(k, nil, owner: me, player: player, own: true))"
        case .defend(let k, let s): return "védi \(huAcc(k, s, owner: me, player: player, own: true))"
        case .castle: return me == player ? "sáncol, így a királyod biztonságosabb helyre kerül" : "sáncol, így az ellenfél királya biztonságosabb helyre kerül"
        case .develop(let k): return "fejleszti \(huAcc(k, nil, owner: me, player: player, own: true))"
        case .openFile(let k, let open): return "\(open ? "nyílt" : "félig nyílt") vonalra állítja \(huAcc(k, nil, owner: me, player: player, own: true))"
        case .passedPawn(let s): return "szabadgyalogot teremt (\(s))"
        case .centre(let ss): return "a centrumért harcol (\(ss.map(\.name).joined(separator: ", ")))"
        case .prepares(let n): return "előkészíti \(Templates.art(hd(n.san))) \(hd(n.san)) lépést"
        case .safe: return me == player ? "minden bábudat védve tartja" : "minden bábuját védve tartja"
        case .moves(let k, let s): return "\(huAcc(k, nil, owner: me, player: player, own: true)) \(Templates.art(s.name)) \(Templates.adj(s)) mezőre viszi"
        }
    }

    /// Subject of a sentence: "Nf3" / "A Hf3" (capitalised at the start).
    static func subject(_ san: String, _ lang: NotationLanguage) -> String {
        lang == .english ? san : Templates.cap(Templates.art(hd(san))) + " " + hd(san)
    }

    static func lower(_ san: String) -> String { Templates.art(hd(san)) + " " + hd(san) }

    // MARK: Hint candidates

    /// "What it does" for one candidate row.
    public static func candidateLine(_ c: Candidate, player: PieceColor, _ lang: NotationLanguage) -> String {
        Templates.cap(phrases(c.purpose, player: player, lang))
    }

    /// One sentence per candidate (the validator checks this as one text).
    public static func hint(_ f: HintFacts, _ lang: NotationLanguage) -> String {
        let rows = f.candidates.map { "\(subject($0.move.san, lang)) \(phrases($0.purpose, player: f.player, lang))." }
        let only = f.candidates.count == 1 ? [lang == .english ? "This is the only good move here." : "Itt ez az egyetlen jó lépés."] : []
        return (rows + only).joined(separator: " ")
    }

    // MARK: Plan

    public static func plan(_ f: PlanFacts, _ lang: NotationLanguage) -> String {
        var out: [String] = []
        for (i, s) in f.steps.prefix(3).enumerated() {
            let what = phrases(s, player: f.player, lang, max: 1)
            if lang == .english {
                let lead = ["A likely plan: first \(s.move.san)", "Then \(s.move.san)", "After that, \(s.move.san)"][i]
                out.append("\(lead) \(what).")
            } else {
                let lead = ["Valószínű terv: először \(lower(s.move.san))", "Utána \(lower(s.move.san))", "Később \(lower(s.move.san))"][i]
                out.append("\(lead) \(what).")
            }
        }
        if out.count == 1 { out.append(lang == .english ? "Look for it before you move." : "Lépés előtt keresd meg ezt a lehetőséget.") }
        return out.joined(separator: " ")
    }

    // MARK: Why?

    static let enSeverity: [Severity: String] = [.inaccuracy: "an inaccuracy", .mistake: "a mistake", .blunder: "a blunder"]

    public static func why(_ f: WhyFacts, _ lang: NotationLanguage) -> String {
        let p = f.purpose, pl = f.player
        if f.subject == .theirs {
            return lang == .english
                ? "Your opponent's \(p.move.san) \(phrases(p, player: pl, lang)). Keep an eye on it when you choose your move."
                : "Az ellenfeled \(hd(p.move.san)) lépése \(phrases(p, player: pl, lang)). Erre figyelj, amikor a lépésedet választod."
        }
        var out: [String] = []
        if let sev = f.severity {
            if lang == .english {
                out.append("\(p.move.san) \(phrases(p, player: pl, lang)), but it was \(enSeverity[sev]!).")
                if let r = f.reply { out.append("Your opponent can answer \(r.move.san), which \(phrases(r, player: pl, lang)).") }
                if let b = f.better { out.append("\(b.move.san) was better: it \(phrases(b, player: pl, lang)).") }
            } else {
                out.append("\(subject(p.move.san, lang)) \(phrases(p, player: pl, lang)), de \(Templates.huSeverity[sev]!) volt.")
                if let r = f.reply { out.append("Az ellenfeled erre \(lower(r.move.san)) lépéssel válaszolhat, ami \(phrases(r, player: pl, lang)).") }
                if let b = f.better { out.append("Jobb lett volna \(lower(b.move.san)), mert ez a lépés \(phrases(b, player: pl, lang)).") }
            }
            return out.joined(separator: " ")
        }
        if lang == .english {
            out.append("\(p.move.san) \(phrases(p, player: pl, lang)). A good move – well played.")
            if let n = f.natural, let sev = f.naturalSeverity {
                var s = "\(n.move.san) would have been \(enSeverity[sev]!)"
                if let r = f.naturalReply { s += ": your opponent would answer \(r.move.san), which \(phrases(r, player: pl, lang))" }
                out.append(s + ".")
            }
        } else {
            out.append("\(subject(p.move.san, lang)) \(phrases(p, player: pl, lang)). Jó lépés, ügyes vagy!")
            if let n = f.natural, let sev = f.naturalSeverity {
                var s = "\(Templates.cap(lower(n.move.san))) \(Templates.huSeverity[sev]!) lett volna"
                if let r = f.naturalReply { s += ": az ellenfeled \(lower(r.move.san)) lépéssel válaszolna, ami \(phrases(r, player: pl, lang))" }
                out.append(s + ".")
            }
        }
        return out.joined(separator: " ")
    }
}
