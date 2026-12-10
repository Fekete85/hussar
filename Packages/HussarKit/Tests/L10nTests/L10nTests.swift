import Foundation
import Testing
@testable import L10n

@Suite("Localization")
struct L10nTests {
    @Test func everyKeyHasEnglishAndHungarian() throws {
        func table(_ lang: String) throws -> [String: String] {
            let url = try #require(L10n.bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: lang))
            return try #require(NSDictionary(contentsOf: url) as? [String: String])
        }
        let en = try table("en"), hu = try table("hu")
        #expect(en.count > 30)
        #expect(Set(en.keys) == Set(hu.keys))
        for (k, v) in hu { #expect(!v.isEmpty, "empty Hungarian for \(k)") }
    }

    @Test func lookupFollowsTheLocale() {
        #expect(L10n.string("New game", locale: Locale(identifier: "hu")) == "Új játszma")
        #expect(L10n.string("New game", locale: Locale(identifier: "en")) == "New game")
        #expect(L10n.code(for: Locale(identifier: "hu_HU")) == "hu")
        #expect(L10n.code(for: Locale(identifier: "de_DE")) == "en")
    }
}
