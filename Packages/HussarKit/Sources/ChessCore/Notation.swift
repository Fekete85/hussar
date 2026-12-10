import Foundation

/// Display language for notation and piece names.
public enum NotationLanguage: String, Codable, Sendable, CaseIterable {
    case english = "en", hungarian = "hu"

    /// Piece letters in display order K, Q, R, B, N.
    var letters: [Character] { self == .english ? ["K", "Q", "R", "B", "N"] : ["K", "V", "B", "F", "H"] }
}

/// Converts between standard SAN (protocols, storage) and localized display SAN.
/// English: K Q R B N. Hungarian: K (király) V (vezér) B (bástya) F (futó) H (huszár).
public enum SANLocalizer {
    private static let standard: [Character] = ["K", "Q", "R", "B", "N"]

    /// Standard SAN → display SAN.
    public static func display(_ san: String, in lang: NotationLanguage) -> String {
        guard lang != .english else { return san }
        return map(san, from: standard, to: lang.letters)
    }

    /// Display SAN typed by the user → standard SAN.
    public static func standardize(_ san: String, from lang: NotationLanguage) -> String {
        guard lang != .english else { return san }
        return map(san, from: lang.letters, to: standard)
    }

    /// Only the piece letter at the start and the promotion letter after "=" are piece letters;
    /// file letters (a–h) are lower case and never touched. "B" is ambiguous between the two
    /// alphabets, so mapping is positional, not a global replace.
    private static func map(_ san: String, from: [Character], to: [Character]) -> String {
        var chars = Array(san)
        func convert(_ i: Int) {
            if let k = from.firstIndex(of: chars[i]) { chars[i] = to[k] }
        }
        if let first = chars.first, first != "O" { convert(0) }
        if let eq = chars.firstIndex(of: "=") , eq + 1 < chars.count { convert(eq + 1) }
        return String(chars)
    }
}

/// Localized piece names (for VoiceOver and the coach). EN and HU.
public enum PieceNames {
    public static func name(_ kind: PieceKind, _ lang: NotationLanguage) -> String {
        switch (lang, kind) {
        case (.english, _): kind.rawValue
        case (.hungarian, .king): "király"
        case (.hungarian, .queen): "vezér"
        case (.hungarian, .rook): "bástya"
        case (.hungarian, .bishop): "futó"
        case (.hungarian, .knight): "huszár"
        case (.hungarian, .pawn): "gyalog"
        }
    }

    public static func colour(_ c: PieceColor, _ lang: NotationLanguage) -> String {
        switch (lang, c) {
        case (.english, .white): "white"
        case (.english, .black): "black"
        case (.hungarian, .white): "világos"
        case (.hungarian, .black): "sötét"
        }
    }
}
