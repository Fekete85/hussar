import Foundation
import SwiftUI

/// All user-facing text lives in one String Catalog (EN + HU) in this target.
/// Views use `Text("key", bundle: .l10n)`; code uses `L10n.string("key", locale:)`.
public enum L10n {
    public static let bundle = Bundle.module

    /// Looks `key` up in the language of `locale` (not the process language), e.g. for the coach.
    public static func string(_ key: String, locale: Locale) -> String {
        let lang = code(for: locale)
        guard let path = Bundle.module.path(forResource: lang, ofType: "lproj"), let b = Bundle(path: path) else { return key }
        return b.localizedString(forKey: key, value: key, table: nil)
    }

    /// A format string with text arguments (%@), looked up in the language of `locale`.
    public static func format(_ key: String, locale: Locale, _ args: CVarArg...) -> String {
        String(format: string(key, locale: locale), locale: locale, arguments: args)
    }

    /// The UI language chosen in Settings ("system", "en", "hu").
    public static let overrideKey = "HussarLanguage"

    /// The locale to put into the SwiftUI environment for the override (nil = system).
    public static func overrideLocale(_ setting: String) -> Locale? {
        setting == "system" ? nil : Locale(identifier: setting)
    }

    /// The effective language code for a locale: "hu" or "en".
    public static func code(for locale: Locale) -> String {
        locale.language.languageCode?.identifier == "hu" ? "hu" : "en"
    }
}

public extension Bundle {
    static var l10n: Bundle { L10n.bundle }
}
