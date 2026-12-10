import Foundation
import ChessCore

/// Deterministic explanations built only from the facts (the fallback when the LLM is off, down,
/// or fails validation). Always correct, a little plain.
public enum Templates {
    public static func explain(_ f: FactSet, _ lang: NotationLanguage) -> String {
        lang == .english ? english(f) : hungarian(f)
    }

    // MARK: English

    static func english(_ f: FactSet) -> String {
        let played = f.played.san, best = f.best.san
        let sev = f.severity.rawValue
        var first: String
        if let r = f.reply, let c = r.captured, let sq = r.capturedSquare {
            first = "\(played) was a \(sev): it lets your opponent take your \(c.rawValue) on \(sq) with \(r.san)."
        } else if let t = (f.playedMotifs + f.replyMotifs).first(where: { $0.kind == .mateThreat }), let san = t.san {
            first = "\(played) was a \(sev): your opponent now threatens mate with \(san)."
        } else if let h = f.playedMotifs.first(where: { $0.kind == .hanging }), let sq = h.squares.first, let p = h.pieces.first {
            first = "After \(played), your \(p.rawValue) on \(sq) is left unprotected."
        } else if let fork = f.replyMotifs.first(where: { $0.kind == .fork }), let r = f.reply {
            first = "\(played) was a \(sev): after \(r.san) your opponent attacks two of your pieces at once (\(fork.squares.dropFirst().map(\.name).joined(separator: ", ")))."
        } else {
            first = "\(played) was a \(sev): it gives your opponent the easier game."
        }
        let second: String
        if f.best.isMate || f.bestMotifs.contains(where: { $0.kind == .mateThreat }) && f.best.givesCheck {
            second = f.best.isMate ? "\(best) would have been checkmate." : "\(best) would have started a mating attack."
        } else if let fork = f.bestMotifs.first(where: { $0.kind == .fork }) {
            let targets = zip(fork.pieces.dropFirst(), fork.squares.dropFirst()).map { "\($0.0.rawValue) on \($0.1)" }
            second = "\(best) attacks your opponent's \(targets.joined(separator: " and ")) at once."
        } else if let c = f.best.captured, let sq = f.best.capturedSquare {
            second = "\(best) wins your opponent's \(c.rawValue) on \(sq)."
        } else if let t = f.bestMotifs.first(where: { $0.kind == .mateThreat }), let san = t.san {
            second = "\(best) threatens mate with \(san)."
        } else if f.best.givesCheck {
            second = "\(best) gives check and keeps the initiative."
        } else {
            second = "\(best) was the better move."
        }
        return first + " " + second
    }

    // MARK: Hungarian

    static let huSeverity: [Severity: String] = [.inaccuracy: "pontatlanság", .mistake: "hiba", .blunder: "durva hiba"]
    static let huYourNom: [PieceKind: String] = [.king: "királyod", .queen: "vezéred", .rook: "bástyád", .bishop: "futód", .knight: "huszárod", .pawn: "gyalogod"]
    static let huYourAcc: [PieceKind: String] = [.king: "királyodat", .queen: "vezéredet", .rook: "bástyádat", .bishop: "futódat", .knight: "huszárodat", .pawn: "gyalogodat"]
    static let huTheirAcc: [PieceKind: String] = [.king: "királyát", .queen: "vezérét", .rook: "bástyáját", .bishop: "futóját", .knight: "huszárját", .pawn: "gyalogját"]
    /// Adjective suffix for a square: "c6-os", "e4-es", "f5-ös".
    static func adj(_ s: Sq) -> String { s.name + ["-es", "-es", "-as", "-es", "-ös", "-os", "-es", "-as"][s.rank] }
    /// "a" or "az" before a word, by how its first letter is pronounced in Hungarian.
    public static func art(_ word: String) -> String {
        guard let c = word.first else { return "a" }
        return "aeiouáéíóöőúüűAEIOUÁÉÍÓÖŐÚÜŰfF15".contains(c) ? "az" : "a"
    }
    public static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    static func hungarian(_ f: FactSet) -> String {
        let played = SANLocalizer.display(f.played.san, in: .hungarian)
        let best = SANLocalizer.display(f.best.san, in: .hungarian)
        let sev = huSeverity[f.severity]!
        var first: String
        if let r = f.reply, let c = r.captured, let sq = r.capturedSquare {
            let reply = SANLocalizer.display(r.san, in: .hungarian)
            first = "\(cap(art(played))) \(played) \(sev) volt: az ellenfeled \(art(reply)) \(reply) lépéssel leütheti \(art(sq.name)) \(adj(sq)) \(huYourAcc[c]!)."
        } else if let t = (f.playedMotifs + f.replyMotifs).first(where: { $0.kind == .mateThreat }), let san = t.san {
            let threat = SANLocalizer.display(san, in: .hungarian)
            first = "\(cap(art(played))) \(played) \(sev) volt: az ellenfeled mattal fenyeget (\(threat))."
        } else if let h = f.playedMotifs.first(where: { $0.kind == .hanging }), let sq = h.squares.first, let p = h.pieces.first {
            first = "\(cap(art(played))) \(played) után \(art(sq.name)) \(adj(sq)) \(huYourNom[p]!) védtelen maradt."
        } else if f.replyMotifs.contains(where: { $0.kind == .fork }), let r = f.reply {
            let reply = SANLocalizer.display(r.san, in: .hungarian)
            first = "\(cap(art(played))) \(played) \(sev) volt: \(art(reply)) \(reply) után az ellenfeled egyszerre két bábudat támadja."
        } else {
            first = "\(cap(art(played))) \(played) \(sev) volt: az ellenfeled kerül könnyebb helyzetbe."
        }
        let second: String
        if f.best.isMate {
            second = "\(cap(art(best))) \(best) matt lett volna."
        } else if let fork = f.bestMotifs.first(where: { $0.kind == .fork }) {
            let targets = zip(fork.pieces.dropFirst(), fork.squares.dropFirst()).map { "\(huTheirAcc[$0.0]!) (\($0.1))" }
            second = "\(cap(art(best))) \(best) egyszerre támadta volna az ellenfél \(targets.joined(separator: " és "))."
        } else if let c = f.best.captured, let sq = f.best.capturedSquare {
            second = "\(cap(art(best))) \(best) leütötte volna az ellenfél \(huTheirAcc[c]!) (\(sq))."
        } else if let t = f.bestMotifs.first(where: { $0.kind == .mateThreat }), let san = t.san {
            second = "\(cap(art(best))) \(best) után mattal fenyegettél volna (\(SANLocalizer.display(san, in: .hungarian)))."
        } else if f.best.givesCheck {
            second = "\(cap(art(best))) \(best) sakkot adott volna, és nálad maradt volna a kezdeményezés."
        } else {
            second = "\(cap(art(best))) \(best) lett volna a jobb lépés."
        }
        return first + " " + second
    }
}
