import Foundation

/// Minimal PGN reader/writer for single games (tags + main line; comments and variations are skipped).
public enum PGN {
    public struct Document: Sendable, Equatable {
        public var tags: [(String, String)]
        public var game: GameState
        public var result: String
        public static func == (a: Document, b: Document) -> Bool {
            a.tags.map { "\($0.0)=\($0.1)" } == b.tags.map { "\($0.0)=\($0.1)" } && a.game == b.game && a.result == b.result
        }
    }

    public static func export(_ game: GameState, tags: [(String, String)] = []) -> String {
        let result = game.outcome?.pgnResult ?? "*"
        var allTags = tags.filter { $0.0 != "Result" && $0.0 != "FEN" && $0.0 != "SetUp" }
        if game.startFEN != GameState.standardFEN {
            allTags += [("SetUp", "1"), ("FEN", game.startFEN)]
        }
        allTags.append(("Result", result))
        var out = allTags.map { "[\($0.0) \"\($0.1.replacingOccurrences(of: "\"", with: "'"))\"]" }.joined(separator: "\n")
        out += "\n\n"
        // Move numbers follow the start position's fullmove number and side to move.
        let parts = game.startFEN.split(separator: " ")
        var number = Int(parts.count > 5 ? parts[5] : "1") ?? 1
        var white = parts.count > 1 ? parts[1] == "w" : true
        var tokens: [String] = []
        for (i, m) in game.moves.enumerated() {
            if white { tokens.append("\(number).") } else if i == 0 { tokens.append("\(number)...") }
            tokens.append(m.san)
            if !white { number += 1 }
            white.toggle()
        }
        tokens.append(result)
        out += wrap(tokens)
        return out + "\n"
    }

    public static func parse(_ text: String) throws -> Document {
        var tags: [(String, String)] = []
        var body = ""
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("["), t.hasSuffix("]"), let sp = t.firstIndex(of: " ") {
                let key = String(t[t.index(after: t.startIndex)..<sp])
                let value = t[sp...].trimmingCharacters(in: CharacterSet(charactersIn: " ]\""))
                tags.append((key, value))
            } else {
                body += line + "\n"
            }
        }
        // remove comments {...}, ;... line comments, variations (...) (nested), NAGs $n
        body = body.replacingOccurrences(of: #"\{[^}]*\}"#, with: " ", options: .regularExpression)
        body = body.replacingOccurrences(of: #";[^\n]*"#, with: " ", options: .regularExpression)
        while body.range(of: #"\([^()]*\)"#, options: .regularExpression) != nil {
            body = body.replacingOccurrences(of: #"\([^()]*\)"#, with: " ", options: .regularExpression)
        }
        body = body.replacingOccurrences(of: #"\$\d+"#, with: " ", options: .regularExpression)
        let fen = tags.first { $0.0 == "FEN" }?.1 ?? GameState.standardFEN
        var game = try GameState(fen: fen)
        var result = tags.first { $0.0 == "Result" }?.1 ?? "*"
        for raw in body.split(whereSeparator: { $0.isWhitespace }) {
            var tok = String(raw)
            if ["1-0", "0-1", "1/2-1/2", "*"].contains(tok) { result = tok; continue }
            tok = tok.replacingOccurrences(of: #"^\d+\.+"#, with: "", options: .regularExpression)
            if tok.isEmpty { continue }
            do { try game.play(san: tok) } catch { throw ChessError.invalidPGN("move \(tok)") }
        }
        if game.outcome == nil {
            switch result {
            case "1-0": game.end(.resigned(winner: .white))
            case "0-1": game.end(.resigned(winner: .black))
            case "1/2-1/2": game.end(.drawAgreed)
            default: break
            }
        }
        return Document(tags: tags.filter { !["Result", "FEN", "SetUp"].contains($0.0) }, game: game, result: result)
    }

    private static func wrap(_ tokens: [String], width: Int = 79) -> String {
        var lines: [String] = [], line = ""
        for t in tokens {
            if line.isEmpty { line = t } else if line.count + 1 + t.count > width { lines.append(line); line = t } else { line += " " + t }
        }
        if !line.isEmpty { lines.append(line) }
        return lines.joined(separator: "\n")
    }
}
