import Foundation
import ChessCore

/// What a coach text may talk about: the squares, moves and pieces (with owners) in its facts.
public protocol GroundingFacts: Sendable {
    var player: PieceColor { get }
    var squares: Set<Sq> { get }
    /// Standard SAN.
    var sanMoves: Set<String> { get }
    var pieces: [FactSet.PieceOnSquare] { get }
    /// Moves whose piece may be named on their from/to squares.
    var moveFacts: [MoveFact] { get }
}

extension FactSet: GroundingFacts {
    public var moveFacts: [MoveFact] { [played, best] + [reply].compactMap { $0 } }
}

/// The hallucination guard (ADR-0003): every square, move, piece-on-square claim, ownership claim
/// and number in a coach text must come from the fact set.
public enum GroundingValidator {
    static let enPieces: [String: PieceKind] = ["king": .king, "queen": .queen, "rook": .rook, "bishop": .bishop, "knight": .knight, "pawn": .pawn]
    /// Hungarian stems (inflected forms start with these).
    static let huPieces: [(String, PieceKind)] = [("király", .king), ("vezér", .queen), ("bástyá", .rook), ("bástya", .rook),
                                                  ("futó", .bishop), ("huszár", .knight), ("gyalog", .pawn)]
    /// Hungarian possessive "your …" forms (huszárod, futódat, bástyádat …).
    static let huYour = try! NSRegularExpression(pattern: "(király|vezér|bástyá|futó|huszár|gyalog)(o|e|ö)?d(at|et|ot|öt|a|e|on|en|ön|ra|re|nak|nek)?\\b")

    public static func validate(_ text: String, facts f: some GroundingFacts, language: NotationLanguage) -> [String] {
        var errs: [String] = []
        if text.split(separator: " ").count < 8 { errs.append("too short") }
        if text.count > 700 { errs.append("too long") }
        let lower = text.lowercased()

        // squares
        let squareRE = try! NSRegularExpression(pattern: "(?<![a-z])([a-h][1-8])(?![0-9])")
        for m in squareRE.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let s = String(text[Range(m.range(at: 1), in: text)!])
            if !f.squares.contains(Sq(s)!) { errs.append("square \(s)") }
        }
        // SAN moves (with piece letters of the language, or pawn captures, or castling)
        let letters = language == .english ? "KQRBN" : "KVBFH"
        let allowed = Set(f.sanMoves.map { strip(SANLocalizer.display($0, in: language)) })
        let sanRE = try! NSRegularExpression(pattern: "(?<![\\w])([\(letters)][a-h]?[1-8]?x?[a-h][1-8](?:=[\(letters)])?|[a-h]x[a-h][1-8](?:=[\(letters)])?|O-O(?:-O)?)")
        for m in sanRE.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let mv = strip(String(text[Range(m.range(at: 1), in: text)!]))
            if !allowed.contains(mv) { errs.append("move \(mv)") }
        }
        // numbers outside squares/moves (scores, move counts the LLM may invent)
        let stripped = sanRE.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        if stripped.range(of: "(?<![a-h])[0-9]", options: .regularExpression) != nil { errs.append("number") }

        // piece-on-square and ownership claims
        let pairs = Set(f.pieces.map { "\($0.piece.rawValue)@\($0.square.name)" })
        // a square can hold pieces of both colours across the fact boards (before / after a capture)
        // whose piece it is: the real boards decide; the board after the (unplayed) best move only
        // counts for a square that is empty on every real board
        let realSquares = Set(f.pieces.filter { !$0.hypothetical }.map(\.square))
        let owners: [String: Set<PieceColor>] = Dictionary(
            f.pieces.filter { !$0.hypothetical || !realSquares.contains($0.square) }.map { ("\($0.piece.rawValue)@\($0.square.name)", [$0.color]) },
            uniquingKeysWith: { $0.union($1) })
        for claim in claims(in: lower, language: language) {
            let key = "\(claim.piece.rawValue)@\(claim.square.name)"
            let moving = f.moveFacts.contains { $0.piece == claim.piece && ($0.to == claim.square || $0.from == claim.square) }
            if !pairs.contains(key) && !moving { errs.append("\(claim.piece.rawValue) on \(claim.square)"); continue }
            if let mine = claim.mine {
                var possible = owners[key] ?? ownerOfMover(f, claim).map { [$0] } ?? []
                // a piece the facts capture there (on a later board of a line) belongs to the other side
                possible.formUnion(f.moveFacts.filter { $0.captured == claim.piece && $0.capturedSquare == claim.square }.map { $0.color.opposite })
                if !possible.isEmpty && !possible.contains(mine ? f.player : f.player.opposite) {
                    errs.append("owner of \(claim.piece.rawValue) on \(claim.square)")
                }
            }
        }
        if language == .hungarian, lower.range(of: "\\b(fehér|fekete)", options: .regularExpression) != nil { errs.append("term fehér/fekete") }
        return errs
    }

    static func strip(_ s: String) -> String { s.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "#", with: "") }

    static func ownerOfMover(_ f: some GroundingFacts, _ c: Claim) -> PieceColor? {
        for m in f.moveFacts where m.piece == c.piece && (m.to == c.square || m.from == c.square) { return m.color }
        return nil
    }

    struct Claim { let piece: PieceKind; let square: Sq; let mine: Bool? }

    /// "your knight on c6", "your opponent's rook on a8", "knight on c6"; "a c6-os huszárod",
    /// "az ellenfél bástyáját (a8)", "huszár a c6-on".
    static func claims(in text: String, language: NotationLanguage) -> [Claim] {
        var out: [Claim] = []
        let ns = text as NSString
        if language == .english {
            let re = try! NSRegularExpression(pattern: "(your opponent's |their |opponent's |your )?(king|queen|rook|bishop|knight|pawn)s? (?:on|from|to|at|in) ([a-h][1-8])")
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let who = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
                let mine: Bool? = who.isEmpty ? nil : (who == "your ")
                out.append(Claim(piece: enPieces[ns.substring(with: m.range(at: 2))]!, square: Sq(ns.substring(with: m.range(at: 3)))!, mine: mine))
            }
        } else {
            let stems = huPieces.map(\.0).joined(separator: "|")
            // "c6-os huszárod" / "c6-os huszár" (square before the piece)
            let before = try! NSRegularExpression(pattern: "([a-h][1-8])-?\\w*\\s+(?:mezőn\\s+(?:álló\\s+)?)?((?:\(stems))\\w*)")
            // "huszárodat (c6)" / "bástyáját (a8)" / "huszár a c6-on" (square after the piece)
            let after = try! NSRegularExpression(pattern: "((?:\(stems))\\w*)\\s+(?:\\(|az?\\s+)([a-h][1-8])")
            for (re, sqGroup, pieceGroup) in [(before, 1, 2), (after, 2, 1)] {
                for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    let word = ns.substring(with: m.range(at: pieceGroup))
                    guard let kind = huPieces.first(where: { word.hasPrefix($0.0) })?.1 else { continue }
                    let start = max(0, m.range.location - 20)
                    let context = ns.substring(with: NSRange(location: start, length: m.range.location - start))
                    let mine: Bool?
                    if huYour.firstMatch(in: word, range: NSRange(location: 0, length: (word as NSString).length)) != nil { mine = true }
                    else if context.contains("ellenfél") || context.contains("ellenfeled") { mine = false }
                    else { mine = nil }
                    out.append(Claim(piece: kind, square: Sq(ns.substring(with: m.range(at: sqGroup)))!, mine: mine))
                }
            }
        }
        return out
    }
}
