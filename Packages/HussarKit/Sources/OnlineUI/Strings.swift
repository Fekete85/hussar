import Foundation
import L10n

/// Localized text outside views (notifications), in the language chosen in Settings.
func L(_ key: String, _ args: CVarArg...) -> String {
    let setting = UserDefaults.standard.string(forKey: L10n.overrideKey) ?? "system"
    let locale = L10n.overrideLocale(setting) ?? Locale.current
    return String(format: L10n.string(key, locale: locale), locale: locale, arguments: args)
}
